// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! The secrets of notifications away from the computer (#214), never in
//! settings.json: the bots' tokens (Telegram's and Discord's) and each
//! channel's keys and addresses. Windows Credential Manager on Windows; on
//! Linux the Secret Service (GNOME Keyring, KWallet) over D-Bus. Named after
//! the app's identifier, so a test build under another one neither reads
//! nor replaces the real app's.

/// One secret: its name, as the Mac's keychain names it, and what the
/// store shows it as.
pub struct Item<'a> {
    pub name: &'a str,
    pub label: &'a str,
}

pub const TELEGRAM: Item<'static> = Item {
    name: "telegram-bot",
    label: "Openbar Telegram bot",
};

/// Why a secret could not be kept.
#[derive(Debug, PartialEq)]
pub enum Failure {
    /// Linux without a Secret Service.
    #[cfg_attr(not(target_os = "linux"), allow(dead_code))]
    NoKeyring,
    Failed,
}

pub use imp::{delete, look, read_all, write};

#[cfg(windows)]
mod imp {
    use windows::Win32::Foundation::{ERROR_NOT_FOUND, FILETIME};
    use windows::Win32::Security::Credentials::{
        CRED_FLAGS, CRED_PERSIST_LOCAL_MACHINE, CRED_TYPE_GENERIC, CREDENTIALW, CredDeleteW,
        CredFree, CredReadW, CredWriteW,
    };
    use windows::core::{HSTRING, PWSTR};

    use super::{Failure, Item};

    /// "Openbar Telegram bot (com.openbar.app)", "Openbar Discord bot
    /// (com.openbar.app)", "Openbar Discord (com.openbar.app)" (the webhook).
    fn target(identifier: &str, item: &Item) -> String {
        format!("{} ({identifier})", item.label)
    }

    fn wide(text: &str) -> Vec<u16> {
        text.encode_utf16().chain(std::iter::once(0)).collect()
    }

    pub fn read_all(identifier: &str, items: &[Item]) -> Vec<Option<String>> {
        items.iter().map(|item| read(identifier, item)).collect()
    }

    fn read(identifier: &str, item: &Item) -> Option<String> {
        look(identifier, item, true).ok().flatten()
    }

    /// Reads one, a store that would not open told apart from one without
    /// it. Windows never asks the person.
    pub fn look(identifier: &str, item: &Item, _ask: bool) -> Result<Option<String>, Failure> {
        let target = HSTRING::from(target(identifier, item));
        unsafe {
            let mut found: *mut CREDENTIALW = std::ptr::null_mut();
            match CredReadW(&target, CRED_TYPE_GENERIC, None, &mut found) {
                Ok(()) => {}
                Err(error) if error.code() == ERROR_NOT_FOUND.to_hresult() => return Ok(None),
                Err(_) => return Err(Failure::Failed),
            }
            let credential = &*found;
            let bytes = std::slice::from_raw_parts(
                credential.CredentialBlob,
                credential.CredentialBlobSize as usize,
            );
            let text = String::from_utf8(bytes.to_vec()).ok();
            CredFree(found as *const _);
            Ok(text)
        }
    }

    pub fn write(identifier: &str, item: &Item, value: &str) -> Result<(), Failure> {
        let mut name = wide(&target(identifier, item));
        let mut user = wide(item.name);
        let mut blob = value.as_bytes().to_vec();
        let credential = CREDENTIALW {
            Flags: CRED_FLAGS(0),
            Type: CRED_TYPE_GENERIC,
            TargetName: PWSTR(name.as_mut_ptr()),
            Comment: PWSTR::null(),
            LastWritten: FILETIME::default(),
            CredentialBlobSize: blob.len() as u32,
            CredentialBlob: blob.as_mut_ptr(),
            Persist: CRED_PERSIST_LOCAL_MACHINE,
            AttributeCount: 0,
            Attributes: std::ptr::null_mut(),
            TargetAlias: PWSTR::null(),
            UserName: PWSTR(user.as_mut_ptr()),
        };
        unsafe { CredWriteW(&credential, 0) }.map_err(|_| Failure::Failed)
    }

    pub fn delete(identifier: &str, item: &Item) -> bool {
        let target = HSTRING::from(target(identifier, item));
        unsafe { CredDeleteW(&target, CRED_TYPE_GENERIC, None).is_ok() }
    }
}

#[cfg(target_os = "linux")]
mod imp {
    use std::collections::HashMap;
    use std::sync::mpsc;
    use std::time::Duration;

    use zbus::blocking::{Connection, Proxy, connection::Builder};
    use zbus::zvariant::{ObjectPath, OwnedObjectPath, OwnedValue, Value};

    use super::{Failure, Item};

    const SERVICE: &str = "org.freedesktop.secrets";
    const PATH: &str = "/org/freedesktop/secrets";
    /// How long the person has to answer the keyring's own window.
    const PROMPT: Duration = Duration::from_secs(120);

    /// The Secret Service's secret: its session, parameters, value and type.
    type Secret = (OwnedObjectPath, Vec<u8>, Vec<u8>, String);

    /// How an item is found: as the Mac's keychain names it.
    fn attributes(identifier: &str, item: &Item) -> HashMap<String, String> {
        HashMap::from([
            ("service".to_owned(), format!("{identifier}.{}", item.name)),
            ("account".to_owned(), item.name.to_owned()),
        ])
    }

    fn connect() -> Option<Connection> {
        Builder::session()
            .ok()?
            .method_timeout(Duration::from_secs(30))
            .build()
            .ok()
    }

    /// Reads them in one session: once the person dismisses the keyring's
    /// window, the rest aren't asked for again.
    pub fn read_all(identifier: &str, items: &[Item]) -> Vec<Option<String>> {
        match connect().and_then(|c| Keyring::open(c).ok()) {
            Some(keyring) => items
                .iter()
                .map(|item| keyring.read(identifier, item))
                .collect(),
            None => items.iter().map(|_| None).collect(),
        }
    }

    /// Reads one, a keyring that would not open told apart from one without
    /// it. Without `ask` no window of the keyring's comes up: what is locked
    /// stays so.
    pub fn look(identifier: &str, item: &Item, ask: bool) -> Result<Option<String>, Failure> {
        let keyring = Keyring::open(connect().ok_or(Failure::NoKeyring)?)?;
        keyring.declined.set(!ask);
        keyring.look(identifier, item)
    }

    pub fn write(identifier: &str, item: &Item, value: &str) -> Result<(), Failure> {
        let keyring = Keyring::open(connect().ok_or(Failure::NoKeyring)?)?;
        match keyring.write(identifier, item, value) {
            Ok(true) => Ok(()),
            _ => Err(Failure::Failed),
        }
    }

    pub fn delete(identifier: &str, item: &Item) -> bool {
        connect()
            .and_then(|c| Keyring::open(c).ok())
            .is_some_and(|k| k.delete(identifier, item).unwrap_or(false))
    }

    /// A plain session with the Secret Service: the secret goes over the
    /// session bus, which only this user's programs reach, as libsecret's
    /// own fallback sends it.
    struct Keyring {
        connection: Connection,
        service: Proxy<'static>,
        session: OwnedObjectPath,
        /// The person dismissed the keyring's window: not asked again.
        declined: std::cell::Cell<bool>,
    }

    impl Keyring {
        fn open(connection: Connection) -> Result<Keyring, Failure> {
            let service = Proxy::new(&connection, SERVICE, PATH, "org.freedesktop.Secret.Service")
                .map_err(|_| Failure::NoKeyring)?;
            let (_, session): (OwnedValue, OwnedObjectPath) = service
                .call("OpenSession", &("plain", Value::from("")))
                .map_err(|_| Failure::NoKeyring)?;
            Ok(Keyring {
                connection,
                service,
                session,
                declined: std::cell::Cell::new(false),
            })
        }

        fn proxy(
            &self,
            path: &OwnedObjectPath,
            interface: &'static str,
        ) -> zbus::Result<Proxy<'static>> {
            Proxy::new(
                &self.connection,
                SERVICE,
                ObjectPath::from(path.clone()),
                interface,
            )
        }

        fn search(
            &self,
            identifier: &str,
            item: &Item,
        ) -> zbus::Result<(Vec<OwnedObjectPath>, Vec<OwnedObjectPath>)> {
            self.service
                .call("SearchItems", &(attributes(identifier, item),))
        }

        /// Unlocks what is locked, asking the person through the keyring's
        /// own window where it must: false when it stays locked.
        fn unlock(&self, objects: Vec<OwnedObjectPath>) -> zbus::Result<bool> {
            if objects.is_empty() {
                return Ok(true);
            }
            let (_, prompt): (Vec<OwnedObjectPath>, OwnedObjectPath) =
                self.service.call("Unlock", &(objects,))?;
            self.prompt(prompt)
        }

        /// Shows the service's window and waits for the person: false when
        /// they dismissed it or let it be.
        fn prompt(&self, path: OwnedObjectPath) -> zbus::Result<bool> {
            if path.as_str() == "/" {
                return Ok(true);
            }
            if self.declined.get() {
                return Ok(false);
            }
            let prompt = self.proxy(&path, "org.freedesktop.Secret.Prompt")?;
            // Listening first, so the answer can't come before it is waited for.
            let mut completed = prompt.receive_signal("Completed")?;
            prompt.call_method("Prompt", &("",))?;
            let (tx, rx) = mpsc::channel();
            std::thread::spawn(move || {
                let dismissed = completed
                    .next()
                    .and_then(|m| m.body().deserialize::<(bool, OwnedValue)>().ok())
                    .is_none_or(|(dismissed, _)| dismissed);
                let _ = tx.send(dismissed);
            });
            let done = match rx.recv_timeout(PROMPT) {
                Ok(dismissed) => !dismissed,
                Err(_) => {
                    // Its window goes, which also ends the wait above.
                    let _ = prompt.call_method("Dismiss", &());
                    false
                }
            };
            self.declined.set(!done);
            Ok(done)
        }

        fn read(&self, identifier: &str, item: &Item) -> Option<String> {
            self.look(identifier, item).ok().flatten()
        }

        fn look(&self, identifier: &str, item: &Item) -> Result<Option<String>, Failure> {
            let failed = |_| Failure::Failed;
            let (mut unlocked, mut locked) = self.search(identifier, item).map_err(failed)?;
            // A locked wallet may not say what it holds.
            if unlocked.is_empty()
                && locked.is_empty()
                && let Some(collection) = self.locked_default()
            {
                if !self.unlock(vec![collection]).map_err(failed)? {
                    return Err(Failure::Failed);
                }
                (unlocked, locked) = self.search(identifier, item).map_err(failed)?;
            }
            let path = match (unlocked.into_iter().next(), locked.into_iter().next()) {
                (Some(path), _) => path,
                (None, Some(path)) => {
                    if !self.unlock(vec![path.clone()]).map_err(failed)? {
                        return Err(Failure::Failed);
                    }
                    path
                }
                (None, None) => return Ok(None),
            };
            let (_, _, value, _): Secret = self
                .proxy(&path, "org.freedesktop.Secret.Item")
                .and_then(|item| item.call("GetSecret", &(&self.session,)))
                .map_err(failed)?;
            String::from_utf8(value)
                .map(Some)
                .map_err(|_| Failure::Failed)
        }

        /// The default collection, while it is locked.
        fn locked_default(&self) -> Option<OwnedObjectPath> {
            let alias: OwnedObjectPath = self.service.call("ReadAlias", &("default",)).ok()?;
            if alias.as_str() == "/" {
                return None;
            }
            self.proxy(&alias, "org.freedesktop.Secret.Collection")
                .ok()?
                .get_property::<bool>("Locked")
                .is_ok_and(|locked| locked)
                .then_some(alias)
        }

        /// The default collection (the login keyring), made where there is
        /// none yet, as libsecret makes it.
        fn collection(&self) -> zbus::Result<Option<OwnedObjectPath>> {
            let alias: OwnedObjectPath = self.service.call("ReadAlias", &("default",))?;
            if alias.as_str() != "/" {
                return Ok(Some(alias));
            }
            let properties = HashMap::from([(
                "org.freedesktop.Secret.Collection.Label",
                Value::from("Login"),
            )]);
            let (made, prompt): (OwnedObjectPath, OwnedObjectPath) = self
                .service
                .call("CreateCollection", &(properties, "default"))?;
            if made.as_str() != "/" {
                return Ok(Some(made));
            }
            if !self.prompt(prompt)? {
                return Ok(None);
            }
            let alias: OwnedObjectPath = self.service.call("ReadAlias", &("default",))?;
            Ok((alias.as_str() != "/").then_some(alias))
        }

        fn write(&self, identifier: &str, item: &Item, value: &str) -> zbus::Result<bool> {
            let Some(collection) = self.collection()? else {
                return Ok(false);
            };
            if !self.unlock(vec![collection.clone()])? {
                return Ok(false);
            }
            let properties = HashMap::from([
                ("org.freedesktop.Secret.Item.Label", Value::from(item.label)),
                (
                    "org.freedesktop.Secret.Item.Attributes",
                    Value::from(attributes(identifier, item)),
                ),
            ]);
            let secret: Secret = (
                self.session.clone(),
                Vec::new(),
                value.as_bytes().to_vec(),
                "text/plain".into(),
            );
            let (made, prompt): (OwnedObjectPath, OwnedObjectPath) = self
                .proxy(&collection, "org.freedesktop.Secret.Collection")?
                .call("CreateItem", &(properties, secret, true))?;
            Ok(made.as_str() != "/" || self.prompt(prompt)?)
        }

        fn delete(&self, identifier: &str, item: &Item) -> zbus::Result<bool> {
            let (unlocked, locked) = self.search(identifier, item)?;
            if !self.unlock(locked.clone())? {
                return Ok(false);
            }
            for path in unlocked.into_iter().chain(locked) {
                let prompt: OwnedObjectPath = self
                    .proxy(&path, "org.freedesktop.Secret.Item")?
                    .call("Delete", &())?;
                if !self.prompt(prompt)? {
                    return Ok(false);
                }
            }
            Ok(true)
        }
    }

    impl Drop for Keyring {
        fn drop(&mut self) {
            if let Ok(session) = self.proxy(&self.session, "org.freedesktop.Secret.Session") {
                let _ = session.call_method("Close", &());
            }
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;
        use crate::linux::testbus::PrivateBus;
        use std::sync::atomic::{AtomicUsize, Ordering};
        use std::sync::{Arc, Mutex};
        use zbus::object_server::SignalEmitter;

        const ID: &str = "com.openbar.test";
        const ITEM: Item<'static> = Item {
            name: "away-discord",
            label: "Openbar Discord",
        };

        /// What a stand-in keyring holds: each item's attributes, value and
        /// whether it is locked.
        type Items = Arc<Mutex<Vec<Option<(HashMap<String, String>, Vec<u8>, bool)>>>>;

        const COLLECTION: &str = "/org/freedesktop/secrets/collection/login";
        const PROMPT_PATH: &str = "/org/freedesktop/secrets/prompt/p1";
        const SESSION: &str = "/org/freedesktop/secrets/session/1";

        fn path(text: &str) -> OwnedObjectPath {
            OwnedObjectPath::try_from(text.to_owned()).unwrap()
        }

        fn item_path(index: usize) -> OwnedObjectPath {
            path(&format!("{COLLECTION}/{index}"))
        }

        struct Service {
            items: Items,
            /// Unlocking asks the person first.
            prompts: bool,
        }

        #[zbus::interface(name = "org.freedesktop.Secret.Service")]
        impl Service {
            fn open_session(
                &self,
                algorithm: String,
                _input: OwnedValue,
            ) -> (OwnedValue, OwnedObjectPath) {
                assert_eq!(algorithm, "plain");
                (
                    OwnedValue::try_from(Value::from("")).unwrap(),
                    path(SESSION),
                )
            }
            fn search_items(
                &self,
                attributes: HashMap<String, String>,
            ) -> (Vec<OwnedObjectPath>, Vec<OwnedObjectPath>) {
                let items = self.items.lock().unwrap();
                let mut unlocked = Vec::new();
                let mut locked = Vec::new();
                for (index, item) in items.iter().enumerate() {
                    let Some((held, _, is_locked)) = item else {
                        continue;
                    };
                    if attributes.iter().all(|(k, v)| held.get(k) == Some(v)) {
                        if *is_locked {
                            locked.push(item_path(index));
                        } else {
                            unlocked.push(item_path(index));
                        }
                    }
                }
                (unlocked, locked)
            }
            fn unlock(
                &self,
                objects: Vec<OwnedObjectPath>,
            ) -> (Vec<OwnedObjectPath>, OwnedObjectPath) {
                if self.prompts {
                    return (Vec::new(), path(PROMPT_PATH));
                }
                (objects, path("/"))
            }
            fn read_alias(&self, name: String) -> OwnedObjectPath {
                assert_eq!(name, "default");
                path(COLLECTION)
            }
        }

        struct Collection(Items);

        #[zbus::interface(name = "org.freedesktop.Secret.Collection")]
        impl Collection {
            fn create_item(
                &self,
                properties: HashMap<String, OwnedValue>,
                secret: Secret,
                replace: bool,
            ) -> (OwnedObjectPath, OwnedObjectPath) {
                assert!(replace);
                let attributes: HashMap<String, String> =
                    properties["org.freedesktop.Secret.Item.Attributes"]
                        .try_clone()
                        .unwrap()
                        .try_into()
                        .unwrap();
                let label: String = properties["org.freedesktop.Secret.Item.Label"]
                    .try_clone()
                    .unwrap()
                    .try_into()
                    .unwrap();
                assert_eq!(label, "Openbar Discord");
                let mut items = self.0.lock().unwrap();
                let same = items
                    .iter()
                    .position(|i| i.as_ref().is_some_and(|(a, _, _)| *a == attributes));
                let index = same.unwrap_or_else(|| {
                    items.push(None);
                    items.len() - 1
                });
                items[index] = Some((attributes, secret.2, false));
                (item_path(index), path("/"))
            }
        }

        struct Stored(Items, usize);

        #[zbus::interface(name = "org.freedesktop.Secret.Item")]
        impl Stored {
            fn get_secret(&self, session: OwnedObjectPath) -> Secret {
                let items = self.0.lock().unwrap();
                let (_, value, locked) = items[self.1].clone().unwrap();
                assert!(!locked, "read only once unlocked");
                (session, Vec::new(), value, "text/plain".into())
            }
            fn delete(&self) -> OwnedObjectPath {
                self.0.lock().unwrap()[self.1] = None;
                path("/")
            }
        }

        struct SessionObject;

        #[zbus::interface(name = "org.freedesktop.Secret.Session")]
        impl SessionObject {
            fn close(&self) {}
        }

        /// The keyring's window: the person unlocks, and every item opens,
        /// or dismisses it. Counts how often it was shown.
        struct Prompt(Items, Arc<AtomicUsize>, bool);

        #[zbus::interface(name = "org.freedesktop.Secret.Prompt")]
        impl Prompt {
            async fn prompt(
                &self,
                _window: String,
                #[zbus(signal_emitter)] emitter: SignalEmitter<'_>,
            ) -> zbus::fdo::Result<()> {
                self.1.fetch_add(1, Ordering::Relaxed);
                if !self.2 {
                    for item in self.0.lock().unwrap().iter_mut().flatten() {
                        item.2 = false;
                    }
                }
                Prompt::completed(&emitter, self.2, Value::from(""))
                    .await
                    .map_err(|e| zbus::fdo::Error::Failed(e.to_string()))
            }
            fn dismiss(&self) {}
            #[zbus(signal)]
            async fn completed(
                emitter: &SignalEmitter<'_>,
                dismissed: bool,
                result: Value<'_>,
            ) -> zbus::Result<()>;
        }

        fn keyring(bus: &PrivateBus, prompts: bool) -> (Connection, Items) {
            let (server, items, _) = keyring_with(bus, prompts, false);
            (server, items)
        }

        fn keyring_with(
            bus: &PrivateBus,
            prompts: bool,
            dismissed: bool,
        ) -> (Connection, Items, Arc<AtomicUsize>) {
            let items: Items = Arc::new(Mutex::new(Vec::new()));
            let shared = items.clone();
            let shown = Arc::new(AtomicUsize::new(0));
            let counted = shown.clone();
            let server = bus.serve(SERVICE, move |b| {
                let mut b = b
                    .serve_at(
                        PATH,
                        Service {
                            items: shared.clone(),
                            prompts,
                        },
                    )
                    .unwrap()
                    .serve_at(COLLECTION, Collection(shared.clone()))
                    .unwrap()
                    .serve_at(SESSION, SessionObject)
                    .unwrap()
                    .serve_at(PROMPT_PATH, Prompt(shared.clone(), counted, dismissed))
                    .unwrap();
                for index in 0..4 {
                    b = b
                        .serve_at(item_path(index), Stored(shared.clone(), index))
                        .unwrap();
                }
                b
            });
            (server, items, shown)
        }

        #[test]
        fn keeps_reads_replaces_and_deletes_a_secret() {
            let Some(bus) = PrivateBus::start() else {
                return;
            };
            let (_server, items) = keyring(&bus, false);
            let keyring = Keyring::open(bus.connect()).unwrap();
            assert_eq!(keyring.read(ID, &ITEM), None);
            assert!(keyring.write(ID, &ITEM, r#"{"url":"a"}"#).unwrap());
            assert!(keyring.write(ID, &ITEM, r#"{"url":"b"}"#).unwrap());
            assert_eq!(
                items.lock().unwrap().iter().flatten().count(),
                1,
                "the same item, replaced"
            );
            let held = items.lock().unwrap()[0].clone().unwrap().0;
            assert_eq!(held["service"], "com.openbar.test.away-discord");
            assert_eq!(held["account"], "away-discord");
            assert_eq!(keyring.read(ID, &ITEM).as_deref(), Some(r#"{"url":"b"}"#));
            // Another build's item stays its own.
            assert_eq!(keyring.read("com.openbar.other", &ITEM), None);
            assert!(keyring.delete(ID, &ITEM).unwrap());
            assert_eq!(keyring.read(ID, &ITEM), None);
            assert!(keyring.delete(ID, &ITEM).unwrap(), "nothing left to delete");
        }

        #[test]
        fn a_locked_item_is_read_once_the_person_unlocks_it() {
            let Some(bus) = PrivateBus::start() else {
                return;
            };
            let (_server, items) = keyring(&bus, true);
            let mut attributes = super::attributes(ID, &ITEM);
            attributes.insert("extra".into(), "kept".into());
            items
                .lock()
                .unwrap()
                .push(Some((attributes, b"secret".to_vec(), true)));
            let keyring = Keyring::open(bus.connect()).unwrap();
            assert_eq!(keyring.read(ID, &ITEM).as_deref(), Some("secret"));
        }

        #[test]
        fn a_dismissed_window_isnt_shown_again_for_the_next_item() {
            let Some(bus) = PrivateBus::start() else {
                return;
            };
            let (_server, items, shown) = keyring_with(&bus, true, true);
            let other = super::super::TELEGRAM;
            for item in [&ITEM, &other] {
                items.lock().unwrap().push(Some((
                    super::attributes(ID, item),
                    b"secret".to_vec(),
                    true,
                )));
            }
            let keyring = Keyring::open(bus.connect()).unwrap();
            assert_eq!(keyring.read(ID, &ITEM), None);
            assert_eq!(keyring.read(ID, &other), None);
            assert_eq!(shown.load(Ordering::Relaxed), 1, "asked once");
        }

        #[test]
        fn without_a_secret_service_saving_says_no_keyring() {
            let Some(bus) = PrivateBus::start() else {
                return;
            };
            assert_eq!(Keyring::open(bus.connect()).err(), Some(Failure::NoKeyring));
        }
    }
}

/// A Mac build of the island is for its pages; nothing is kept there.
#[cfg(not(any(windows, target_os = "linux")))]
mod imp {
    use super::{Failure, Item};

    pub fn read_all(_: &str, items: &[Item]) -> Vec<Option<String>> {
        items.iter().map(|_| None).collect()
    }

    pub fn write(_: &str, _: &Item, _: &str) -> Result<(), Failure> {
        Err(Failure::Failed)
    }

    pub fn delete(_: &str, _: &Item) -> bool {
        false
    }
}
