//! Types 100 characters into the file and reports when each one is on screen, as described in
//! bench/README.md.

use std::{
    fs,
    path::PathBuf,
    sync::{Arc, Mutex},
    thread,
    time::Duration,
};

use gpui_kit::{component::input::InputEvent, *};
use objc2::{class, msg_send, runtime::AnyObject};
use objc2_foundation::{NSPoint, NSString};

use crate::{Document, now};

const TEXT: &str = "{\"key\": [1, \"x";
const KEYS: usize = 100;

pub struct Typing {
    path: PathBuf,
    sent: Arc<Mutex<Vec<i64>>>,
    changed: usize,
    drawn: usize,
    shown: Vec<i64>,
    _changes: Subscription,
}

impl Document {
    pub fn start_typing(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let Some(path) = std::env::var_os("SKYED_BENCH_KEYS") else {
            return;
        };
        self.editor.update(cx, |editor, cx| {
            // Typing over a quote that the editor added isn't a change, so it couldn't be counted.
            editor.set_auto_close(false, window, cx);
            let middle = editor.text().len() / 2;
            editor.set_selected_range(middle..middle, cx);
            let mut start = editor.cursor_position();
            start.character = 0;
            editor.set_cursor_position(start, window, cx);
        });
        let changes = cx.subscribe(&self.editor, |document, _, event: &InputEvent, _| {
            if let (InputEvent::Change, Some(typing)) = (event, &mut document.typing) {
                typing.changed += 1;
            }
        });
        let sent = Arc::new(Mutex::new(Vec::new()));
        self.typing = Some(Typing {
            path: path.into(),
            sent: sent.clone(),
            changed: 0,
            drawn: 0,
            shown: Vec::new(),
            _changes: changes,
        });
        // SAFETY: called on the main thread, and both calls have these signatures.
        let window: isize = unsafe {
            let app: *mut AnyObject = msg_send![class!(NSApplication), sharedApplication];
            let window: *mut AnyObject = msg_send![app, keyWindow];
            msg_send![window, windowNumber]
        };
        thread::spawn(move || {
            thread::sleep(Duration::from_secs(1));
            for character in TEXT.chars().cycle().take(KEYS) {
                press(character, window, &sent);
                thread::sleep(Duration::from_millis(100));
            }
        });
    }

    /// Called while drawing. The next refresh picks this drawing up, and the one after that is when
    /// it is on screen.
    pub fn report_keys(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let Some(typing) = &mut self.typing else {
            return;
        };
        let new = typing.changed - typing.drawn;
        if new == 0 {
            return;
        }
        typing.drawn = typing.changed;
        let document = cx.entity();
        window.on_next_frame(move |window, _| {
            window.on_next_frame(move |_, cx| {
                document.update(cx, |document, _| document.keys_shown(new));
            });
        });
    }

    fn keys_shown(&mut self, new: usize) {
        let Some(typing) = &mut self.typing else {
            return;
        };
        typing.shown.extend(std::iter::repeat_n(now(), new));
        if typing.shown.len() < KEYS {
            return;
        }
        let lines: String = std::iter::zip(typing.sent.lock().unwrap().iter(), &typing.shown)
            .map(|(sent, shown)| format!("{sent} {shown}\n"))
            .collect();
        let part = typing.path.with_extension("part");
        if let Err(error) = fs::write(&part, lines).and_then(|()| fs::rename(&part, &typing.path)) {
            eprintln!("couldn't report the key presses: {error}");
        }
        self.typing = None;
    }
}

fn press(character: char, window: isize, sent: &Mutex<Vec<i64>>) {
    // US key codes, and whether Shift is down.
    let (code, shift): (u16, bool) = match character {
        '{' => (33, true),
        '"' => (39, true),
        'k' => (40, false),
        'e' => (14, false),
        'y' => (16, false),
        ':' => (41, true),
        ' ' => (49, false),
        '[' => (33, false),
        '1' => (18, false),
        ',' => (43, false),
        _ => (7, false),
    };
    let characters = NSString::from_str(&character.to_string());
    let flags: usize = if shift { 1 << 17 } else { 0 };
    // 10 is a key going down, 11 is a key going up.
    for kind in [10_usize, 11] {
        // SAFETY: the signatures match AppKit's, and Apple allows posting from any thread.
        unsafe {
            let process: *mut AnyObject = msg_send![class!(NSProcessInfo), processInfo];
            let timestamp: f64 = msg_send![process, systemUptime];
            let event: *mut AnyObject = msg_send![class!(NSEvent),
                keyEventWithType: kind, location: NSPoint::new(0.0, 0.0), modifierFlags: flags,
                timestamp: timestamp, windowNumber: window,
                context: std::ptr::null_mut::<AnyObject>(),
                characters: &*characters, charactersIgnoringModifiers: &*characters,
                isARepeat: false, keyCode: code];
            let app: *mut AnyObject = msg_send![class!(NSApplication), sharedApplication];
            if kind == 10 {
                sent.lock().unwrap().push(now());
            }
            let _: () = msg_send![app, postEvent: event, atStart: false];
        }
    }
}
