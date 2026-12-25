// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV and the Openbar contributors

//! One GET of a feed or a site's page with the validators its server gave
//! last time (If-None-Match, If-Modified-Since): WinHTTP on Windows, libsoup
//! (the web view's own network stack) on Linux, so the system's proxy and TLS
//! settings apply. Redirects are followed, no cookies are kept, compressed
//! answers are unpacked, 20 s per step and `MAXIMUM_SIZE` at most.

use super::model::MAXIMUM_SIZE;

pub struct Answer {
    pub status: u16,
    pub body: Vec<u8>,
    pub etag: Option<String>,
    pub last_modified: Option<String>,
    /// Where the answer came from after redirects.
    pub url: String,
}

const ACCEPT: &str = "application/rss+xml, application/atom+xml, application/feed+json, application/xml;q=0.9, text/xml;q=0.9, text/html;q=0.8, */*;q=0.5";
const STEP_SECONDS: u32 = 20;

fn agent() -> String {
    format!(
        "Openbar/{} (RSS; +https://github.com/wrr-studio/OpenBar)",
        env!("CARGO_PKG_VERSION")
    )
}

/// None when the server could not be reached or the answer was too large.
pub fn get(url: &str, etag: Option<&str>, last_modified: Option<&str>) -> Option<Answer> {
    imp::get(url, etag, last_modified)
}

#[cfg(windows)]
mod imp {
    use super::*;
    use windows::Win32::Networking::WinHttp::*;
    use windows::core::{HSTRING, PCWSTR};

    struct Handle(*mut core::ffi::c_void);
    impl Drop for Handle {
        fn drop(&mut self) {
            if !self.0.is_null() {
                unsafe {
                    let _ = WinHttpCloseHandle(self.0);
                }
            }
        }
    }

    fn header(request: *mut core::ffi::c_void, level: u32) -> Option<String> {
        let mut buffer = vec![0u16; 1024];
        let mut size = (buffer.len() * 2) as u32;
        unsafe {
            WinHttpQueryHeaders(
                request,
                level,
                PCWSTR::null(),
                Some(buffer.as_mut_ptr().cast()),
                &mut size,
                std::ptr::null_mut(),
            )
            .ok()?;
        }
        let text = String::from_utf16_lossy(&buffer[..(size as usize / 2).min(buffer.len())]);
        let text = text.trim().to_string();
        (!text.is_empty()).then_some(text)
    }

    pub fn get(url: &str, etag: Option<&str>, last_modified: Option<&str>) -> Option<Answer> {
        let parsed = url::Url::parse(url).ok()?;
        let secure = match parsed.scheme() {
            "https" => true,
            "http" => false,
            _ => return None,
        };
        let host = parsed
            .host_str()?
            .trim_start_matches('[')
            .trim_end_matches(']')
            .to_string();
        let port = parsed.port_or_known_default()?;
        let mut path = parsed.path().to_string();
        if let Some(query) = parsed.query() {
            path.push('?');
            path.push_str(query);
        }
        let mut headers = format!("Accept: {ACCEPT}\r\n");
        if let Some(etag) = etag {
            headers.push_str(&format!("If-None-Match: {etag}\r\n"));
        }
        if let Some(last_modified) = last_modified {
            headers.push_str(&format!("If-Modified-Since: {last_modified}\r\n"));
        }
        let headers: Vec<u16> = headers.encode_utf16().collect();
        let step = (STEP_SECONDS * 1000) as i32;
        unsafe {
            let session = Handle(WinHttpOpen(
                &HSTRING::from(agent()),
                WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                PCWSTR::null(),
                PCWSTR::null(),
                0,
            ));
            if session.0.is_null() {
                return None;
            }
            WinHttpSetTimeouts(session.0, step, step, step, step).ok()?;
            let decompression = (WINHTTP_DECOMPRESSION_FLAG_GZIP
                | WINHTTP_DECOMPRESSION_FLAG_DEFLATE)
                .to_le_bytes();
            // Windows 8.1 and later; an older one just gets the plain answer.
            let _ = WinHttpSetOption(
                Some(session.0),
                WINHTTP_OPTION_DECOMPRESSION,
                Some(&decompression),
            );
            let connect = Handle(WinHttpConnect(session.0, &HSTRING::from(host), port, 0));
            if connect.0.is_null() {
                return None;
            }
            let flags = if secure {
                WINHTTP_FLAG_SECURE
            } else {
                WINHTTP_OPEN_REQUEST_FLAGS(0)
            };
            let request = Handle(WinHttpOpenRequest(
                connect.0,
                &HSTRING::from("GET"),
                &HSTRING::from(path),
                PCWSTR::null(),
                PCWSTR::null(),
                std::ptr::null(),
                flags | WINHTTP_FLAG_REFRESH,
            ));
            if request.0.is_null() {
                return None;
            }
            let no_cookies = WINHTTP_DISABLE_COOKIES.to_le_bytes();
            WinHttpSetOption(
                Some(request.0),
                WINHTTP_OPTION_DISABLE_FEATURE,
                Some(&no_cookies),
            )
            .ok()?;
            WinHttpAddRequestHeaders(request.0, &headers, WINHTTP_ADDREQ_FLAG_ADD).ok()?;
            WinHttpSendRequest(request.0, None, None, 0, 0, 0).ok()?;
            WinHttpReceiveResponse(request.0, std::ptr::null_mut()).ok()?;
            let mut status = 0u32;
            let mut size = 4u32;
            WinHttpQueryHeaders(
                request.0,
                WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                PCWSTR::null(),
                Some((&mut status as *mut u32).cast()),
                &mut size,
                std::ptr::null_mut(),
            )
            .ok()?;
            let mut final_url = vec![0u16; 2048];
            let mut length = (final_url.len() * 2) as u32;
            let url = if WinHttpQueryOption(
                request.0,
                WINHTTP_OPTION_URL,
                Some(final_url.as_mut_ptr().cast()),
                &mut length,
            )
            .is_ok()
            {
                String::from_utf16_lossy(&final_url[..(length as usize / 2).min(final_url.len())])
                    .trim_end_matches('\0')
                    .to_string()
            } else {
                url.to_string()
            };
            let mut body = Vec::new();
            let mut buffer = vec![0u8; 64 << 10];
            loop {
                let mut read = 0u32;
                WinHttpReadData(
                    request.0,
                    buffer.as_mut_ptr().cast(),
                    buffer.len() as u32,
                    &mut read,
                )
                .ok()?;
                if read == 0 {
                    break;
                }
                body.extend_from_slice(&buffer[..read as usize]);
                if body.len() > MAXIMUM_SIZE {
                    return None;
                }
            }
            Some(Answer {
                status: status as u16,
                body,
                etag: header(request.0, WINHTTP_QUERY_ETAG),
                last_modified: header(request.0, WINHTTP_QUERY_LAST_MODIFIED),
                url,
            })
        }
    }
}

#[cfg(target_os = "linux")]
mod imp {
    use std::time::{Duration, Instant};

    use gtk::glib::translate::IntoGlib;

    use super::*;
    use crate::linux::net::Client;

    /// A server that trickles a byte every few seconds does not hold the check for ever.
    const WHOLE: Duration = Duration::from_secs(60);

    pub fn get(url: &str, etag: Option<&str>, last_modified: Option<&str>) -> Option<Answer> {
        let client = Client::new(STEP_SECONDS, &agent());
        let message = soup::Message::new("GET", url).ok()?;
        if let Some(headers) = message.request_headers() {
            headers.append("Accept", ACCEPT);
            if let Some(etag) = etag {
                headers.append("If-None-Match", etag);
            }
            if let Some(last_modified) = last_modified {
                headers.append("If-Modified-Since", last_modified);
            }
        }
        let until = Instant::now() + WHOLE;
        let stream = client.send(&message, until).ok()?;
        let status = u16::try_from(message.status().into_glib()).unwrap_or(0);
        let response = message.response_headers();
        let read = |name: &str| {
            response
                .as_ref()
                .and_then(|h| h.one(name))
                .map(|v| v.to_string())
                .filter(|v| !v.trim().is_empty())
        };
        let etag = read("ETag");
        let last_modified = read("Last-Modified");
        let final_url = message
            .uri()
            .map(|u| u.to_str().to_string())
            .unwrap_or_else(|| url.to_string());
        let mut body = Vec::new();
        loop {
            let chunk = client.read(&stream, 64 << 10, until).ok()?;
            if chunk.is_empty() {
                break;
            }
            body.extend_from_slice(&chunk);
            if body.len() > MAXIMUM_SIZE {
                return None;
            }
        }
        Some(Answer {
            status,
            body,
            etag,
            last_modified,
            url: final_url,
        })
    }
}

/// A Mac build of the island is for its pages; feeds are read on Windows and Linux.
#[cfg(not(any(windows, target_os = "linux")))]
mod imp {
    use super::*;

    pub fn get(_url: &str, _etag: Option<&str>, _last_modified: Option<&str>) -> Option<Answer> {
        let _ = (ACCEPT, STEP_SECONDS, MAXIMUM_SIZE, agent());
        None
    }
}
