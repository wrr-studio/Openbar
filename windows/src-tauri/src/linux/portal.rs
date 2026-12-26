// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! A picture of the desktop from the desktop portal (#659), for a Wayland
//! compositor that gives it no other way: GNOME. The first time, the desktop
//! asks the person whether Openbar may; its answer is kept in its settings.
//! The portal writes the whole desktop to a file, which is ours to delete.

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc;
use std::time::Duration;

use gtk::gdk_pixbuf::Pixbuf;
use gtk::gio;
use gtk::gio::prelude::FileExt;
use zbus::MatchRule;
use zbus::blocking::{Connection, MessageIterator, Proxy};
use zbus::message::Type;
use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value};

const NAME: &str = "org.freedesktop.portal.Desktop";
const PATH: &str = "/org/freedesktop/portal/desktop";
const SCREENSHOT: &str = "org.freedesktop.portal.Screenshot";
const REQUEST: &str = "org.freedesktop.portal.Request";

/// How long the person has to answer the desktop's question.
const ANSWER: Duration = Duration::from_secs(60);

/// Why there is no picture.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refused {
    /// No portal here, or one that takes no screenshots.
    Missing,
    /// The person said no, now or before, or didn't answer.
    NotAllowed,
    /// It said yes and gave nothing to read.
    Failed,
}

/// Whether the desktop's portal takes screenshots.
pub fn available() -> bool {
    Connection::session().is_ok_and(|bus| takes_screenshots(&bus))
}

fn takes_screenshots(bus: &Connection) -> bool {
    Proxy::new(bus, NAME, PATH, SCREENSHOT)
        .and_then(|portal| portal.get_property::<u32>("version"))
        .is_ok()
}

/// A picture of the whole desktop, once the person allows it.
pub fn picture() -> Result<Pixbuf, Refused> {
    let bus = Connection::session().map_err(|_| Refused::Missing)?;
    let file = ask(&bus, ANSWER)?;
    let picture = Pixbuf::from_file(&file).map_err(|_| Refused::Failed);
    // GNOME keeps it among the person's own pictures.
    let _ = std::fs::remove_file(&file);
    picture
}

/// Asks for the picture and waits for the answer: the file it is in.
fn ask(bus: &Connection, wait: Duration) -> Result<PathBuf, Refused> {
    static ASKED: AtomicU32 = AtomicU32::new(0);
    if !takes_screenshots(bus) {
        return Err(Refused::Missing);
    }
    // Listening first: the answer may come before the call returns.
    let rule = MatchRule::builder()
        .msg_type(Type::Signal)
        .interface(REQUEST)
        .and_then(|rule| rule.member("Response"))
        .map_err(|_| Refused::Failed)?
        .build();
    let answers =
        MessageIterator::for_match_rule(rule, bus, Some(16)).map_err(|_| Refused::Failed)?;
    let (tx, rx) = mpsc::channel();
    std::thread::spawn(move || {
        for message in answers.flatten() {
            let Some(path) = message.header().path().map(|p| p.to_string()) else {
                continue;
            };
            let Ok(answer) = message
                .body()
                .deserialize::<(u32, HashMap<String, OwnedValue>)>()
            else {
                continue;
            };
            if tx.send((path, answer)).is_err() {
                return;
            }
        }
    });

    let token = format!(
        "openbar{}_{}",
        std::process::id(),
        ASKED.fetch_add(1, Ordering::Relaxed)
    );
    let options: HashMap<&str, Value> = HashMap::from([
        ("handle_token", Value::from(token)),
        ("interactive", Value::from(false)),
    ]);
    let request: OwnedObjectPath = Proxy::new(bus, NAME, PATH, SCREENSHOT)
        .and_then(|portal| portal.call("Screenshot", &("", options)))
        .map_err(|_| Refused::Failed)?;
    let until = std::time::Instant::now() + wait;
    loop {
        let left = until.saturating_duration_since(std::time::Instant::now());
        let Ok((path, (response, results))) = rx.recv_timeout(left) else {
            // Its question goes away with the request.
            let _ = Proxy::new(bus, NAME, request.as_str(), REQUEST)
                .and_then(|r| r.call_method("Close", &()));
            return Err(Refused::NotAllowed);
        };
        if path != request.as_str() {
            continue;
        }
        if response != 0 {
            return Err(Refused::NotAllowed);
        }
        return results
            .get("uri")
            .and_then(|uri| <&str>::try_from(uri).ok())
            .and_then(|uri| gio::File::for_uri(uri).path())
            .ok_or(Refused::Failed);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::linux::testbus::PrivateBus;
    use zbus::blocking::connection::Builder;
    use zbus::object_server::SignalEmitter;

    /// The portal as the desktop has it: answers with `response` and `uri`, after someone else's.
    struct Portal {
        response: Option<u32>,
        uri: String,
    }

    struct Request;

    #[zbus::interface(name = "org.freedesktop.portal.Request")]
    impl Request {
        fn close(&self) {}
        #[zbus(signal)]
        async fn response(
            emitter: &SignalEmitter<'_>,
            response: u32,
            results: HashMap<String, Value<'_>>,
        ) -> zbus::Result<()>;
    }

    #[zbus::interface(name = "org.freedesktop.portal.Screenshot")]
    impl Portal {
        #[zbus(property, name = "version")]
        fn version(&self) -> u32 {
            2
        }

        async fn screenshot(
            &self,
            _parent: String,
            options: HashMap<String, OwnedValue>,
            #[zbus(connection)] bus: &zbus::Connection,
        ) -> zbus::fdo::Result<OwnedObjectPath> {
            assert!(
                !bool::try_from(&options["interactive"]).unwrap(),
                "Openbar has a selection of its own"
            );
            let token = <&str>::try_from(&options["handle_token"]).unwrap();
            let path = format!("{PATH}/request/1_2/{token}");
            if let Some(response) = self.response {
                for (path, response, uri) in [
                    (format!("{PATH}/request/1_2/another"), 0, "file:///wrong"),
                    (path.clone(), response, self.uri.as_str()),
                ] {
                    let emitter = SignalEmitter::new(bus, path).unwrap();
                    let results = HashMap::from([("uri".to_owned(), Value::from(uri))]);
                    Request::response(&emitter, response, results)
                        .await
                        .unwrap();
                }
            }
            Ok(OwnedObjectPath::try_from(path).unwrap())
        }
    }

    fn answer(response: Option<u32>, uri: &str) -> Option<Result<PathBuf, Refused>> {
        let bus = PrivateBus::start()?;
        let portal = Portal {
            response,
            uri: uri.to_owned(),
        };
        let _serving = bus.serve(NAME, |builder: Builder<'static>| {
            builder.serve_at(PATH, portal).unwrap()
        });
        Some(ask(&bus.connect(), Duration::from_millis(1500)))
    }

    #[test]
    fn the_portals_picture_is_the_one_asked_for() {
        let Some(got) = answer(Some(0), "file:///home/me/Pictures/Screenshot%201.png") else {
            return;
        };
        assert_eq!(
            got,
            Ok(PathBuf::from("/home/me/Pictures/Screenshot 1.png")),
            "not another request's"
        );
        assert_eq!(answer(Some(0), "").unwrap(), Err(Refused::Failed));
    }

    #[test]
    fn a_no_and_no_answer_at_all_are_told_from_no_portal() {
        let Some(no) = answer(Some(2), "") else {
            return;
        };
        assert_eq!(no, Err(Refused::NotAllowed));
        assert_eq!(answer(Some(1), "").unwrap(), Err(Refused::NotAllowed));
        assert_eq!(answer(None, "").unwrap(), Err(Refused::NotAllowed));
        let empty = PrivateBus::start().unwrap();
        assert_eq!(
            ask(&empty.connect(), Duration::from_millis(500)),
            Err(Refused::Missing)
        );
        assert!(!takes_screenshots(&empty.connect()));
    }

    /// By hand in a GNOME session, or a headless one with the permission given:
    /// OPENBAR_LIVE_SHOT=/tmp/shot.png GDK_BACKEND=x11 cargo test live_portal -- --ignored --nocapture
    #[test]
    #[ignore = "takes a picture of the desktop in use"]
    fn live_portal() {
        assert!(available(), "a portal that takes screenshots");
        let (monitor, rect) =
            crate::capture::monitor_under_cursor().expect("a display under the pointer");
        let frame = crate::capture::snapshot::take(monitor, rect).expect("a picture");
        println!("{rect:?}: {} x {}", frame.width, frame.height);
        assert_eq!(
            (frame.width as i32, frame.height as i32),
            (rect.width, rect.height)
        );
        if let Ok(path) = std::env::var("OPENBAR_LIVE_SHOT") {
            let png = crate::shell::encode_png(&frame.rgba, frame.width, frame.height).unwrap();
            std::fs::write(path, png).unwrap();
        }
    }
}
