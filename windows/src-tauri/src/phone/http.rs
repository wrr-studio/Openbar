// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! The HTTPS calls of notifications away from the computer (#214):
//! Telegram's Bot API (with its long poll), Discord's webhook and Discord's
//! bot (#497), whose calls carry headers of their own and whose answers'
//! headers tell its rate limits. Windows' own TLS through reqwest, libsoup
//! (the web view's network stack) on Linux, so no OpenSSL comes along. No
//! cookies, no cache, no redirects.

use std::time::Duration;

use serde_json::Value;

use super::notifier::Web;

/// What came back.
pub struct Reply {
    pub status: u16,
    pub body: Vec<u8>,
    /// The answer's headers, their names in lower case.
    pub headers: Vec<(String, String)>,
}

/// How long a call may take; Telegram's long poll asks for more.
pub const STEP: Duration = Duration::from_secs(20);

fn agent() -> String {
    format!("Openbar/{}", env!("CARGO_PKG_VERSION"))
}

/// What the Bot API and Discord are sent.
pub const JSON: &str = "application/json";

/// Sends `body` as `kind` with `method` (POST, PATCH), or nothing with no
/// kind (a GET): what came back, or none when nothing did within `timeout`.
pub fn send(
    method: &str,
    url: &str,
    kind: Option<&str>,
    body: &[u8],
    timeout: Duration,
) -> Option<Reply> {
    imp::send(method, url, &[], kind, body, timeout)
}

/// The same with headers of its own (Discord's `Authorization`, and its
/// `User-Agent` in place of Openbar's).
pub fn send_with(
    method: &str,
    url: &str,
    headers: &[(&str, &str)],
    kind: Option<&str>,
    body: &[u8],
    timeout: Duration,
) -> Option<Reply> {
    imp::send(method, url, headers, kind, body, timeout)
}

/// The channels' network.
pub struct Live;

impl Web for Live {
    fn send(&self, method: &str, url: &str, body: &Value) -> Option<(u16, Value)> {
        let reply = send(method, url, Some(JSON), body.to_string().as_bytes(), STEP)?;
        Some((
            reply.status,
            serde_json::from_slice(&reply.body).unwrap_or(Value::Null),
        ))
    }
}

#[cfg(windows)]
mod imp {
    use std::sync::OnceLock;

    use super::*;

    /// Made once and kept, so no client is ever dropped on the async
    /// runtime. Each call says how long it may take.
    fn client() -> Option<&'static reqwest::blocking::Client> {
        static CLIENT: OnceLock<Option<reqwest::blocking::Client>> = OnceLock::new();
        CLIENT
            .get_or_init(|| {
                reqwest::blocking::Client::builder()
                    .redirect(reqwest::redirect::Policy::none())
                    .user_agent(agent())
                    .timeout(None)
                    .build()
                    .ok()
            })
            .as_ref()
    }

    pub fn send(
        method: &str,
        url: &str,
        headers: &[(&str, &str)],
        kind: Option<&str>,
        body: &[u8],
        timeout: Duration,
    ) -> Option<Reply> {
        let method = reqwest::Method::from_bytes(method.as_bytes()).ok()?;
        let mut request = client()?
            .request(method, url)
            .timeout(timeout)
            .header("Cache-Control", "no-store");
        // A request's own headers win over the client's (its User-Agent too).
        for (name, value) in headers {
            request = request.header(*name, *value);
        }
        if let Some(kind) = kind {
            request = request.header("Content-Type", kind).body(body.to_vec());
        }
        let response = request.send().ok()?;
        let status = response.status().as_u16();
        let headers = response
            .headers()
            .iter()
            .filter_map(|(name, value)| {
                Some((
                    name.as_str().to_ascii_lowercase(),
                    value.to_str().ok()?.to_owned(),
                ))
            })
            .collect();
        let body = response.bytes().ok()?.to_vec();
        Some(Reply {
            status,
            body,
            headers,
        })
    }
}

#[cfg(target_os = "linux")]
mod imp {
    use std::time::Instant;

    use gtk::glib;

    use super::*;
    use crate::linux::net::Client;

    pub fn send(
        method: &str,
        url: &str,
        headers: &[(&str, &str)],
        kind: Option<&str>,
        body: &[u8],
        timeout: Duration,
    ) -> Option<Reply> {
        let seconds = timeout.as_secs().clamp(1, 600) as u32;
        // libsoup puts the session's User-Agent over a request's own.
        let user_agent = headers
            .iter()
            .find(|(name, _)| name.eq_ignore_ascii_case("user-agent"))
            .map_or_else(agent, |(_, value)| (*value).to_owned());
        let client = Client::new(seconds, &user_agent);
        let message = soup::Message::new(method, url).ok()?;
        message.set_flags(soup::MessageFlags::NO_REDIRECT);
        if let Some(request_headers) = message.request_headers() {
            request_headers.append("Cache-Control", "no-store");
            for (name, value) in headers {
                if !name.eq_ignore_ascii_case("user-agent") {
                    request_headers.replace(name, value);
                }
            }
        }
        // A GET goes without a body: libsoup would send one, and a server may refuse it.
        if let Some(kind) = kind {
            let bytes = glib::Bytes::from(body);
            message.set_request_body_from_bytes(Some(kind), Some(&bytes));
        }
        // The step limit is per read; this one is for the whole call.
        let until = Instant::now() + timeout;
        let reply = client.send_and_read(&message, until).ok()?;
        let status = u16::try_from(message.status_code())
            .ok()
            .filter(|s| *s > 0)?;
        let mut headers = Vec::new();
        if let Some(response_headers) = message.response_headers() {
            response_headers.foreach(|name, value| {
                headers.push((name.to_ascii_lowercase(), value.to_owned()));
            });
        }
        Some(Reply {
            status,
            body: reply,
            headers,
        })
    }
}

/// A Mac build of the island is for its pages; nothing here is called there.
#[cfg(not(any(windows, target_os = "linux")))]
mod imp {
    use super::*;

    pub fn send(
        _: &str,
        _: &str,
        _: &[(&str, &str)],
        _: Option<&str>,
        _: &[u8],
        _: Duration,
    ) -> Option<Reply> {
        let _ = agent();
        None
    }
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    use super::*;
    use std::io::{BufRead, BufReader, Read, Write};
    use std::net::TcpListener;
    use std::sync::{Arc, mpsc};
    use std::time::Instant;

    /// A stand-in server: answers each request with `answer`, after
    /// `pause`, and hands back the request's head and body.
    fn serve(answer: &'static str, pause: Duration) -> (u16, mpsc::Receiver<(String, Vec<u8>)>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let (tx, rx) = mpsc::channel();
        std::thread::spawn(move || {
            for mut connection in listener.incoming().flatten() {
                let mut reader = BufReader::new(connection.try_clone().unwrap());
                let mut head = String::new();
                let mut length = 0usize;
                loop {
                    let mut line = String::new();
                    if reader.read_line(&mut line).unwrap_or(0) == 0 {
                        break;
                    }
                    if let Some(v) = line.to_ascii_lowercase().strip_prefix("content-length:") {
                        length = v.trim().parse().unwrap_or(0);
                    }
                    head.push_str(&line);
                    if line.trim().is_empty() {
                        break;
                    }
                }
                let mut body = vec![0u8; length];
                let _ = reader.read_exact(&mut body);
                let _ = tx.send((head, body));
                std::thread::sleep(pause);
                let _ = connection.write_all(answer.as_bytes());
            }
        });
        (port, rx)
    }

    #[test]
    fn posts_and_patches_json_and_reads_the_answer() {
        let (port, seen) = serve(
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\nConnection: close\r\n\r\n{\"id\":\"42\"}",
            Duration::ZERO,
        );
        let url = format!("http://127.0.0.1:{port}/hook");
        let got = Live.send("POST", &url, &serde_json::json!({"a": 1}));
        assert_eq!(got, Some((200, serde_json::json!({"id": "42"}))));
        let (head, body) = seen.recv_timeout(Duration::from_secs(5)).unwrap();
        assert!(head.starts_with("POST /hook HTTP/1.1"), "{head}");
        let lower = head.to_ascii_lowercase();
        assert!(lower.contains("content-type: application/json"), "{head}");
        assert!(lower.contains("user-agent: openbar/"), "{head}");
        assert!(!lower.contains("cookie"), "{head}");
        assert_eq!(body, br#"{"a":1}"#);
        Live.send("PATCH", &url, &serde_json::json!({}));
        let (head, _) = seen.recv_timeout(Duration::from_secs(5)).unwrap();
        assert!(head.starts_with("PATCH /hook HTTP/1.1"), "{head}");
    }

    #[test]
    fn a_redirect_is_not_followed_and_nothing_listening_is_none() {
        let (port, seen) = serve(
            "HTTP/1.1 307 Temporary Redirect\r\nLocation: http://127.0.0.1:9/x\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            Duration::ZERO,
        );
        let url = format!("http://127.0.0.1:{port}/");
        let reply = send("POST", &url, Some(JSON), b"{}", STEP).unwrap();
        assert_eq!(reply.status, 307);
        seen.recv_timeout(Duration::from_secs(5)).unwrap();
        assert!(seen.recv_timeout(Duration::from_millis(300)).is_err());
        let closed = TcpListener::bind("127.0.0.1:0")
            .unwrap()
            .local_addr()
            .unwrap()
            .port();
        assert!(
            send(
                "POST",
                &format!("http://127.0.0.1:{closed}/"),
                Some(JSON),
                b"{}",
                STEP
            )
            .is_none()
        );
    }

    #[test]
    fn an_error_status_still_brings_its_body_and_a_slow_server_times_out() {
        // Telegram explains a refusal in the body of a 4xx.
        let (port, _seen) = serve(
            "HTTP/1.1 409 Conflict\r\nContent-Length: 14\r\nConnection: close\r\n\r\n{\"ok\":false}  ",
            Duration::ZERO,
        );
        let reply = send(
            "POST",
            &format!("http://127.0.0.1:{port}/"),
            Some(JSON),
            b"{}",
            STEP,
        )
        .unwrap();
        assert_eq!(reply.status, 409);
        assert_eq!(&reply.body[..12], br#"{"ok":false}"#);
        // The long poll's limit holds for a server that never answers.
        let (port, _seen) = serve("", Duration::from_secs(30));
        let started = Instant::now();
        let reply = send(
            "POST",
            &format!("http://127.0.0.1:{port}/"),
            Some(JSON),
            b"{}",
            Duration::from_secs(2),
        );
        assert!(reply.is_none());
        assert!(started.elapsed() < Duration::from_secs(10));
    }

    #[test]
    fn a_get_goes_without_a_body_and_a_form_with_its_own_type() {
        let (port, seen) = serve(
            "HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\nPNG",
            Duration::ZERO,
        );
        let url = format!("http://127.0.0.1:{port}/file/bot1:x/photos/a.jpg");
        let reply = send("GET", &url, None, b"ignored", STEP).unwrap();
        assert_eq!(reply.body, b"PNG");
        let (head, body) = seen.recv_timeout(Duration::from_secs(5)).unwrap();
        assert!(
            head.starts_with("GET /file/bot1:x/photos/a.jpg HTTP/1.1"),
            "{head}"
        );
        let lower = head.to_ascii_lowercase();
        assert!(!lower.contains("content-type"), "{head}");
        assert!(body.is_empty());
        let (port, seen) = serve(
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}",
            Duration::ZERO,
        );
        let kind = "multipart/form-data; boundary=b0";
        send(
            "POST",
            &format!("http://127.0.0.1:{port}/"),
            Some(kind),
            b"--b0--\r\n",
            STEP,
        )
        .unwrap();
        let (head, body) = seen.recv_timeout(Duration::from_secs(5)).unwrap();
        assert!(
            head.to_ascii_lowercase()
                .contains("content-type: multipart/form-data; boundary=b0"),
            "{head}"
        );
        assert_eq!(body, b"--b0--\r\n");
    }

    #[test]
    fn a_calls_own_headers_go_and_the_answers_come_back() {
        let (port, seen) = serve(
            "HTTP/1.1 429 Too Many Requests\r\nContent-Type: application/json\r\nX-RateLimit-Bucket: abc123\r\nX-RateLimit-Reset-After: 1.5\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}",
            Duration::ZERO,
        );
        let reply = send_with(
            "PATCH",
            &format!("http://127.0.0.1:{port}/api/v10/channels/1/messages/2"),
            &[
                ("Authorization", "Bot secret"),
                ("User-Agent", "DiscordBot (https://openbar.run, 1.0)"),
            ],
            Some(JSON),
            b"{}",
            STEP,
        )
        .unwrap();
        assert_eq!(reply.status, 429);
        let header = |name: &str| {
            reply
                .headers
                .iter()
                .find(|(n, _)| n == name)
                .map(|(_, v)| v.as_str())
        };
        assert_eq!(header("x-ratelimit-bucket"), Some("abc123"));
        assert_eq!(header("x-ratelimit-reset-after"), Some("1.5"));
        assert_eq!(header("x-missing"), None);
        let (head, _) = seen.recv_timeout(Duration::from_secs(5)).unwrap();
        let lower = head.to_ascii_lowercase();
        assert!(lower.contains("authorization: bot secret"), "{head}");
        assert!(
            lower.contains("user-agent: discordbot (https://openbar.run, 1.0)"),
            "its own agent, not Openbar's: {head}"
        );
        assert_eq!(lower.matches("user-agent:").count(), 1, "{head}");
        // Without headers of its own, a call goes as before.
        let (port, seen) = serve(
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}",
            Duration::ZERO,
        );
        send("GET", &format!("http://127.0.0.1:{port}/"), None, &[], STEP).unwrap();
        let (head, _) = seen.recv_timeout(Duration::from_secs(5)).unwrap();
        let lower = head.to_ascii_lowercase();
        assert!(lower.contains("user-agent: openbar/"), "{head}");
        assert!(!lower.contains("authorization"), "{head}");
    }

    /// Away for good, at no particular time of day.
    struct Away;

    impl super::super::notifier::Host for Away {
        fn locked(&self) -> bool {
            true
        }
        fn idle(&self) -> f64 {
            0.0
        }
        fn minute(&self) -> u32 {
            600
        }
        fn weekday(&self) -> u32 {
            3
        }
        fn focus_on(&self) -> Option<bool> {
            None
        }
        fn now(&self) -> f64 {
            crate::sessions::service::now()
        }
        fn keep_secret(
            &self,
            _: super::super::channels::Kind,
            _: Option<&str>,
        ) -> Result<(), String> {
            Ok(())
        }
        fn changed(&self, _: &super::super::notifier::AwayStatus) {}
    }

    #[test]
    fn a_request_reaches_discord_through_the_notifiers_own_threads() {
        use super::super::channels::{ChannelSettings, Kind, Secret};
        use super::super::messages::Settings;
        use super::super::notifier::Notifier;
        use crate::sessions::models::Permission;

        let (port, seen) = serve(
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 10\r\nConnection: close\r\n\r\n{\"id\":\"9\"}",
            Duration::ZERO,
        );
        let notifier = Notifier::new(
            Arc::new(Away),
            Arc::new(Live),
            Settings::default(),
            vec![ChannelSettings::new(Kind::Discord)],
        );
        notifier.start();
        notifier.secrets_loaded(std::collections::HashMap::from([(
            Kind::Discord,
            Secret {
                url: Some(format!("http://127.0.0.1:{port}/api/webhooks/1/abc")),
            },
        )]));
        let mut s = crate::sessions::sample::waiting(1, "/w", 0.0);
        s.id = "s1".into();
        s.project = "web".into();
        let mut p = Permission::new("r1", "Bash", None, false, 0.0);
        p.set_content("ls", true, Some(2));
        s.permission = Some(p);
        s.later_asks = Vec::new();
        notifier.publish(&[s]);
        let (head, body) = seen.recv_timeout(Duration::from_secs(10)).unwrap();
        assert!(
            head.starts_with("POST /api/webhooks/1/abc?wait=true HTTP/1.1"),
            "{head}"
        );
        let json: Value = serde_json::from_slice(&body).unwrap();
        assert!(
            json["content"]
                .as_str()
                .unwrap()
                .contains("Wants to run a command."),
            "{json}"
        );
        assert_eq!(json["allowed_mentions"], serde_json::json!({"parse": []}));
        // Its answer is read: the message's id is kept for the edit.
        for _ in 0..200 {
            if notifier.status().channels[0].problem.is_none()
                && !notifier.pending_edits().is_empty()
            {
                break;
            }
            std::thread::sleep(Duration::from_millis(10));
        }
        assert_eq!(notifier.pending_edits(), ["9"]);
    }
}
