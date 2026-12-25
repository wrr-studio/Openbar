// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! HTTPS on Linux, where Windows has WinHTTP and reqwest: libsoup, the web
//! view's own network stack. Everything here that uses it goes through
//! `Client`: covers, the price list, the speed test, feeds and calendars, the
//! usage ping, the speech model and notifications away from the computer.
//!
//! libsoup hangs a connection on the main context of the thread that asks,
//! and a thread without one of its own gets the app's. The window's thread
//! then works on the same HTTP/2 connection as the thread that asked, which
//! libsoup before 3.2 has no guard against: the AppImage carries 3.0.7, from
//! the Ubuntu 22.04 it is built on, and Openbar went down with a song's cover.
//! So each client brings a context of its own and turns it while it waits.
//!
//! libsoup's blocking calls are no use there: nothing turns the context during
//! them, so a body over HTTP/2 stops after its first 32 MB and the connection
//! stays open when all is done. `Client` only looks blocking from outside.

use std::cell::{Cell, RefCell};
use std::future::Future;
use std::marker::PhantomData;
use std::rc::Rc;
use std::time::{Duration, Instant};

use gtk::gio::{self, prelude::*};
use gtk::glib;
use gtk::glib::translate::ToGlibPtr;
use soup::prelude::*;

/// How long a connection may take to say goodbye before its socket is closed.
const GOODBYE: Duration = Duration::from_millis(500);

/// One session of requests, all made on the thread that made it. No cookies
/// and no cache. Clients of one thread go in the reverse order they came.
pub struct Client {
    // Fields drop in order: the session lets go of its connections while the
    // lane is still there to close them.
    session: soup::Session,
    lane: Lane,
    step: Duration,
}

impl Client {
    /// `step` seconds limit each step of a request: getting an answer, and every piece of its body.
    /// They are timed here and not by libsoup, whose 3.0 crashes when its own clock ends a request
    /// over HTTP/2, and does not tell one that its connection broke.
    pub fn new(step: u32, agent: &str) -> Client {
        let lane = Lane::new();
        let session = soup::Session::builder()
            .idle_timeout(step)
            .user_agent(agent)
            .build();
        lane.session.set(Some(&session));
        Client {
            session,
            lane,
            step: Duration::from_secs(step.into()),
        }
    }

    /// Sends `message` and waits for the answer's start, no longer than `until`.
    pub fn send(
        &self,
        message: &soup::Message,
        until: Instant,
    ) -> Result<gio::InputStream, glib::Error> {
        self.lane.watch(message);
        let sent = self.session.send_future(message, glib::Priority::DEFAULT);
        let sent = self.lane.wait(until.min(Instant::now() + self.step), sent);
        if message.status_code() == 0 {
            self.lane.unanswered.set(true);
        }
        sent
    }

    /// The next piece of an answer, `most` bytes at the most; empty at its end.
    pub fn read(
        &self,
        stream: &gio::InputStream,
        most: usize,
        until: Instant,
    ) -> Result<glib::Bytes, glib::Error> {
        let piece = stream.read_bytes_future(most, glib::Priority::DEFAULT);
        self.lane.wait(until.min(Instant::now() + self.step), piece)
    }

    /// Sends `message` and brings the whole answer.
    pub fn send_and_read(
        &self,
        message: &soup::Message,
        until: Instant,
    ) -> Result<Vec<u8>, glib::Error> {
        let stream = self.send(message, until)?;
        let mut body = Vec::new();
        loop {
            let piece = self.read(&stream, 64 << 10, until)?;
            if piece.is_empty() {
                return Ok(body);
            }
            body.extend_from_slice(&piece);
        }
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        // The line may take nothing more, and the session's goodbye over TLS would wait for it.
        if self.lane.unanswered.get() {
            self.lane.cut();
        }
    }
}

/// This thread's own main context for as long as it lives, and what was made on it.
struct Lane {
    context: glib::MainContext,
    /// Stays after its client for as long as a request given up on is still ending.
    session: glib::WeakRef<soup::Session>,
    connections: Rc<RefCell<Vec<glib::WeakRef<gio::SocketConnection>>>>,
    /// Whether a request was given up on before its answer.
    unanswered: Cell<bool>,
    /// The context is this thread's, so its lane stays here too.
    _here: PhantomData<*const ()>,
}

impl Lane {
    fn new() -> Lane {
        // GIO makes these two once and tells them of changes on the context
        // they were first asked for on: that has to be the app's, which stays.
        let _ = (
            gio::ProxyResolver::default(),
            gio::NetworkMonitor::default(),
        );
        let context = glib::MainContext::new();
        // SAFETY: the context is alive, and `drop` pops it on this same thread.
        unsafe { glib::ffi::g_main_context_push_thread_default(context.to_glib_none().0) };
        Lane {
            context,
            session: glib::WeakRef::new(),
            connections: Rc::default(),
            unanswered: Cell::new(false),
            _here: PhantomData,
        }
    }

    /// Notes the connections made for `message`.
    fn watch(&self, message: &soup::Message) {
        let connections = self.connections.clone();
        // By name: `connect_network_event` counts on a connection with every
        // step, and the steps before there is one come without.
        message.connect_local("network-event", false, move |values| {
            let event = values.get(1)?.get::<gio::SocketClientEvent>().ok()?;
            let stream = values.get(2)?.get::<Option<gio::IOStream>>().ok()??;
            if event == gio::SocketClientEvent::Connected
                && let Ok(connection) = stream.downcast::<gio::SocketConnection>()
            {
                connections.borrow_mut().push(connection.downgrade());
            }
            None
        });
    }

    /// Turns the context until `work` is done or `until` has come. Work that
    /// is too late is cancelled, and not waited for: libsoup 3.0 does not
    /// hear a cancel in the middle of an upload.
    fn wait<T>(
        &self,
        until: Instant,
        work: impl Future<Output = Result<T, glib::Error>>,
    ) -> Result<T, glib::Error> {
        let late = || glib::Error::new(gio::IOErrorEnum::TimedOut, "The request took too long");
        // Bytes that come faster than the clock counts would never let it ring.
        if Instant::now() >= until {
            return Err(late());
        }
        // The clock counts whole milliseconds; one more, so it never rings early.
        let left = until.saturating_duration_since(Instant::now()) + Duration::from_millis(1);
        self.context
            .block_on(glib::future_with_timeout(left, work))
            .unwrap_or_else(|_| Err(late()))
    }

    /// The connections still open.
    fn open(&self) -> Vec<gio::SocketConnection> {
        let connections = self.connections.borrow();
        connections
            .iter()
            .filter_map(|connection| connection.upgrade())
            .filter(|connection| !connection.is_closed())
            .collect()
    }

    /// Closes what is open without a goodbye; whether there was anything.
    fn cut(&self) -> bool {
        let left = self.open();
        for connection in &left {
            let _ = connection.socket().close();
        }
        !left.is_empty()
    }

    /// Whether anything made here is still to end.
    fn busy(&self) -> bool {
        self.context.pending() || self.session.upgrade().is_some() || !self.open().is_empty()
    }

    /// Turns the context until all made on it has ended, for `GOODBYE` at the most.
    fn settle(&self) {
        let until = Instant::now() + GOODBYE;
        // Wakes the context when nothing else does.
        let clock = glib::timeout_source_new(GOODBYE, None, glib::Priority::DEFAULT, || {
            glib::ControlFlow::Continue
        });
        clock.attach(Some(&self.context));
        while Instant::now() < until && self.busy() {
            self.context.iteration(true);
        }
        clock.destroy();
    }
}

impl Drop for Lane {
    fn drop(&mut self) {
        // An HTTP/2 connection closes in turns of the context.
        self.settle();
        // One is left when its line is too full to take the goodbye, or its request was given up on.
        if self.cut() {
            self.settle();
        }
        // SAFETY: `new` pushed it on this thread, which a lane never leaves.
        unsafe { glib::ffi::g_main_context_pop_thread_default(self.context.to_glib_none().0) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use rustls::pki_types::{CertificateDer, PrivateKeyDer, pem::PemObject};
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::sync::{Arc, mpsc};

    /// Made for these tests and trusted by nothing: the server is on 127.0.0.1.
    const KEY: &str = "-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgRyWBeR+LkV8OcGtZ
Ny6gafHwduI/rpT2R7+Tpk/l2LOhRANCAASyCufFyYdw6mFK8bk1tfXRfZiUWALC
GgqAqxt5xd+rlyxId/C/AglcQ3MVFGnUNom2E/NTcIZahbvurWaubIEh
-----END PRIVATE KEY-----";
    const CERTIFICATE: &str = "-----BEGIN CERTIFICATE-----
MIIBlTCCATugAwIBAgIUDr1DuCmMdGWkgmx0C1cu7oHsCwkwCgYIKoZIzj0EAwIw
JzElMCMGA1UEAwwcb3BlbmJhciB0ZXN0LCBsb2NhbGhvc3Qgb25seTAgFw0yNjEy
MjUxOTMwMDVaGA8yMTI2MTIwMTE5MzAwNVowJzElMCMGA1UEAwwcb3BlbmJhciB0
ZXN0LCBsb2NhbGhvc3Qgb25seTBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABLIK
58XJh3DqYUrxuTW19dF9mJRYAsIaCoCrG3nF36uXLEh38L8CCVxDcxUUadQ2ibYT
81NwhlqFu+6tZq5sgSGjQzBBMB0GA1UdDgQWBBQqYhUdAFlt8r4KGRThKyWccpsy
HDAPBgNVHRMBAf8EBTADAQH/MA8GA1UdEQQIMAaHBH8AAAEwCgYIKoZIzj0EAwID
SAAwRQIhALfFIGg6iAD+hWt2HfX/RvQkY3O/xWUVAzKO3j/cwU27AiBX3EuVz0aE
upXHdp0o2/9PX8wRO7dVnCLk+ohuUlmuDg==
-----END CERTIFICATE-----";

    /// How a connection ended.
    #[derive(Debug, PartialEq)]
    enum End {
        /// With HTTP/2's GOAWAY.
        Goodbye,
        /// The socket went without one.
        Cut,
    }

    /// What a request gets.
    #[derive(Clone, Copy, PartialEq)]
    enum Answer {
        /// So many bytes.
        Whole(usize),
        /// So many bytes of a longer body, then no more of it.
        Quiet(usize),
        /// So many bytes of a longer body, then the connection closes.
        Broken(usize),
        Nothing,
    }
    use Answer::*;

    /// An HTTP/2 server of its own, so libsoup of any version meets the same one.
    fn serve(answer: Answer) -> (String, mpsc::Receiver<End>) {
        #[allow(deprecated)]
        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let mut config = rustls::ServerConfig::builder_with_provider(provider)
            .with_safe_default_protocol_versions()
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(
                vec![CertificateDer::from_pem_slice(CERTIFICATE.as_bytes()).unwrap()],
                PrivateKeyDer::from_pem_slice(KEY.as_bytes()).unwrap(),
            )
            .unwrap();
        config.alpn_protocols = vec![b"h2".to_vec()];
        let config = Arc::new(config);
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("https://{}/", listener.local_addr().unwrap());
        let (tx, ended) = mpsc::channel();
        std::thread::spawn(move || {
            for tcp in listener.incoming().flatten() {
                let (config, tx) = (config.clone(), tx.clone());
                std::thread::spawn(move || {
                    let tls = rustls::ServerConnection::new(config).unwrap();
                    let mut said = false;
                    let _ = talk(&mut rustls::StreamOwned::new(tls, tcp), answer, &mut said);
                    let _ = tx.send(if said { End::Goodbye } else { End::Cut });
                });
            }
        });
        (url, ended)
    }

    fn frame(kind: u8, flags: u8, stream: u32, payload: &[u8]) -> Vec<u8> {
        let mut bytes = (payload.len() as u32).to_be_bytes()[1..].to_vec();
        bytes.extend([kind, flags]);
        bytes.extend(stream.to_be_bytes());
        bytes.extend(payload);
        bytes
    }

    /// One connection, to its end; `said` when the client said goodbye.
    fn talk(
        line: &mut (impl Read + Write),
        answer: Answer,
        said: &mut bool,
    ) -> std::io::Result<()> {
        const DATA: u8 = 0;
        const HEADERS: u8 = 1;
        const SETTINGS: u8 = 4;
        const PING: u8 = 6;
        const GOAWAY: u8 = 7;
        const WINDOW_UPDATE: u8 = 8;
        const LAST: u8 = 1;
        const END_HEADERS: u8 = 4;
        let number = |b: &[u8]| i64::from(u32::from_be_bytes(b[..4].try_into().unwrap()));
        let mut preface = [0u8; 24];
        line.read_exact(&mut preface)?;
        line.write_all(&frame(SETTINGS, 0, 0, &[]))?;
        let (mut whole, mut first, mut each) = (65_535i64, 65_535i64, 0i64);
        let (mut stream, mut left) = (0u32, 0usize);
        let block = vec![7u8; 16_384];
        loop {
            let mut head = [0u8; 9];
            line.read_exact(&mut head)?;
            let mut payload = vec![0; number(&[0, head[0], head[1], head[2]]) as usize];
            line.read_exact(&mut payload)?;
            let (kind, flags, on) = (head[3], head[4], number(&head[5..]) as u32);
            match kind {
                SETTINGS if flags & LAST == 0 => {
                    for setting in payload.chunks(6).filter(|s| s[..2] == [0, 4]) {
                        first = number(&setting[2..]);
                    }
                    line.write_all(&frame(SETTINGS, LAST, 0, &[]))?;
                }
                PING if flags & LAST == 0 => line.write_all(&frame(PING, LAST, 0, &payload))?,
                WINDOW_UPDATE if on == 0 => whole += number(&payload),
                WINDOW_UPDATE => each += number(&payload),
                GOAWAY => *said = true,
                HEADERS => {
                    if let Whole(size) | Quiet(size) | Broken(size) = answer {
                        (stream, left, each) = (on, size, first);
                        // 0x88 is ":status: 200" in HPACK's own table.
                        line.write_all(&frame(HEADERS, END_HEADERS, on, &[0x88]))?;
                    }
                }
                _ => {}
            }
            while left > 0 && whole > 0 && each > 0 {
                let n = (left as i64).min(whole).min(each).min(16_384);
                left -= n as usize;
                (whole, each) = (whole - n, each - n);
                let last = matches!(answer, Whole(_)) && left == 0;
                let flags = if last { LAST } else { 0 };
                line.write_all(&frame(DATA, flags, stream, &block[..n as usize]))?;
                if left == 0 && matches!(answer, Broken(_)) {
                    return Ok(());
                }
            }
        }
    }

    fn ask(url: &str) -> soup::Message {
        let message = soup::Message::new("GET", url).unwrap();
        message.connect_accept_certificate(|_, _, _| true);
        message
    }

    fn soon(seconds: u64) -> Instant {
        Instant::now() + Duration::from_secs(seconds)
    }

    /// The bytes that came for one request of a client of its own.
    fn fetch(url: &str) -> Result<usize, glib::Error> {
        let client = Client::new(5, "Openbar/test");
        let (message, until) = (ask(url), soon(20));
        let stream = client.send(&message, until)?;
        assert_eq!(message.http_version(), soup::HTTPVersion::Http20);
        let mut total = 0;
        loop {
            match client.read(&stream, 64 << 10, until)?.len() {
                0 => return Ok(total),
                n => total += n,
            }
        }
    }

    /// With libsoup 3.0 and requests on the app's loop, covers fail to come or
    /// the whole test run goes down with one.
    #[test]
    fn requests_and_the_apps_loop_do_not_meet_on_a_connection() {
        let (url, _ended) = serve(Whole(224_841));
        let worker = std::thread::spawn(move || {
            for _ in 0..60 {
                assert_eq!(fetch(&url), Ok(224_841));
            }
        });
        let app = glib::MainContext::default();
        while !worker.is_finished() {
            if !app.iteration(false) {
                std::thread::sleep(Duration::from_micros(50));
            }
        }
        worker.join().unwrap();
    }

    #[test]
    fn a_body_longer_than_the_first_window_comes_whole() {
        // The window is 32 MB, the speech model 60.
        let (url, _ended) = serve(Whole(80_000_000));
        assert_eq!(fetch(&url), Ok(80_000_000));
    }

    #[test]
    fn a_client_that_is_done_leaves_no_connection_open() {
        let (url, ended) = serve(Whole(1_000));
        for _ in 0..3 {
            assert_eq!(fetch(&url), Ok(1_000));
            let end = ended.recv_timeout(Duration::from_secs(3));
            assert_eq!(end, Ok(End::Goodbye));
        }
        // Also when the answer is dropped half read.
        let (url, ended) = serve(Whole(50_000_000));
        let client = Client::new(5, "Openbar/test");
        let stream = client.send(&ask(&url), soon(5)).unwrap();
        assert!(!client.read(&stream, 1_000, soon(5)).unwrap().is_empty());
        drop(stream);
        drop(client);
        assert!(ended.recv_timeout(Duration::from_secs(3)).is_ok());
    }

    #[test]
    fn a_request_past_its_time_ends_then_and_its_connection_with_it() {
        let (url, ended) = serve(Nothing);
        let started = Instant::now();
        let client = Client::new(20, "Openbar/test");
        let until = Instant::now() + Duration::from_millis(400);
        let late = client.send(&ask(&url), until).unwrap_err();
        assert!(late.matches(gio::IOErrorEnum::TimedOut), "{late}");
        assert!(Instant::now() >= until, "not before its time either");
        drop(client);
        assert!(ended.recv_timeout(Duration::from_secs(3)).is_ok());
        let took = started.elapsed();
        assert!(took < Duration::from_secs(3), "{took:?}");
    }

    #[test]
    fn a_body_that_breaks_off_fails_within_a_step() {
        // The whole limit is half an hour for the speech model.
        for answer in [Quiet(100_000), Broken(100_000)] {
            let (url, _ended) = serve(answer);
            let started = Instant::now();
            let client = Client::new(1, "Openbar/test");
            assert!(client.send_and_read(&ask(&url), soon(30)).is_err());
            let took = started.elapsed();
            assert!(took < Duration::from_secs(5), "{took:?}");
        }
    }

    /// With libsoup 3.0 and the step on its sockets, this one ends the whole test run.
    #[test]
    fn a_request_nobody_answers_fails_within_a_step() {
        let (url, _ended) = serve(Nothing);
        for _ in 0..2 {
            let started = Instant::now();
            let client = Client::new(1, "Openbar/test");
            assert!(client.send(&ask(&url), soon(30)).is_err());
            drop(client);
            let took = started.elapsed();
            assert!(took < Duration::from_secs(5), "{took:?}");
        }
    }

    #[test]
    fn bytes_that_keep_coming_do_not_outlast_the_whole_limit() {
        let (url, _ended) = serve(Whole(1 << 30));
        let started = Instant::now();
        let client = Client::new(5, "Openbar/test");
        assert!(
            client
                .send_and_read(&ask(&url), started + Duration::from_millis(500))
                .is_err()
        );
        let took = started.elapsed();
        assert!(took < Duration::from_secs(3), "{took:?}");
    }

    #[test]
    fn a_client_that_is_gone_leaves_no_session() {
        // Given up on while it looks for the address, or on the way there.
        for milliseconds in [0, 1, 5] {
            let client = Client::new(5, "Openbar/test");
            let until = Instant::now() + Duration::from_millis(milliseconds);
            let _ = client.send(&ask("https://openbar.invalid/"), until);
            let session = client.session.downgrade();
            drop(client);
            assert!(session.upgrade().is_none(), "{milliseconds} ms");
        }
    }

    #[test]
    fn a_thread_has_a_loop_of_its_own_only_while_its_client_lives() {
        let own = glib::MainContext::thread_default;
        assert_eq!(own(), None);
        let client = Client::new(5, "Openbar/test");
        assert_eq!(own().as_ref(), Some(&client.lane.context));
        assert_ne!(own(), Some(glib::MainContext::default()));
        let second = Client::new(5, "Openbar/test");
        assert_eq!(own().as_ref(), Some(&second.lane.context));
        drop(second);
        assert_eq!(own().as_ref(), Some(&client.lane.context));
        drop(client);
        assert_eq!(own(), None);
    }

    #[test]
    fn no_other_file_makes_a_session_on_the_apps_loop() {
        fn look(folder: &std::path::Path, found: &mut Vec<String>) {
            for entry in std::fs::read_dir(folder).unwrap().flatten() {
                let path = entry.path();
                if path.is_dir() {
                    look(&path, found);
                } else if path.extension().is_some_and(|e| e == "rs") {
                    let text = std::fs::read_to_string(&path).unwrap();
                    let imported = |l: &str| l.contains("use soup::{") && l.contains("Session");
                    if text.contains("soup::Session") || text.lines().any(imported) {
                        found.push(path.file_name().unwrap().to_string_lossy().into_owned());
                    }
                }
            }
        }
        let mut found = Vec::new();
        let source = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("src");
        look(&source, &mut found);
        assert_eq!(found, ["net.rs"], "ask the network through net::Client");
    }
}
