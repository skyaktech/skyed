//! Throwaway prototype for step 2.2: opens files, shows, scrolls, edits, highlights and saves them,
//! and logs when their first text is on screen.

mod typing;

use std::{
    fs, io,
    path::{Path, PathBuf},
    time::Instant,
};

use futures::{StreamExt, channel::mpsc};
use gpui_kit::{
    component::{
        Theme,
        input::{CursorBlink, Editor, EditorState},
    },
    *,
};

actions!(skyed, [Quit, Save]);

/// PLAN.md: highlighting switches off above 1 MB.
const MAX_HIGHLIGHTED_BYTES: usize = 1_000_000;

struct Document {
    path: PathBuf,
    editor: Entity<EditorState>,
    /// When the file was requested, until its first text is on screen.
    requested: Option<Instant>,
    typing: Option<typing::Typing>,
}

impl Document {
    fn new(
        path: PathBuf,
        text: String,
        requested: Instant,
        window: &mut Window,
        cx: &mut App,
    ) -> Self {
        let language = match path.extension().and_then(|extension| extension.to_str()) {
            Some("rs") if text.len() <= MAX_HIGHLIGHTED_BYTES => "rust",
            Some("json") if text.len() <= MAX_HIGHLIGHTED_BYTES => "json",
            _ => "text",
        };
        let editor = cx.new(|cx| {
            EditorState::new(window, cx)
                .language(language)
                .folding(false)
                .searchable(false)
                .soft_wrap(false)
                .default_value(text)
        });
        editor.update(cx, |editor, cx| editor.focus(window, cx));
        Self {
            path,
            editor,
            requested: Some(requested),
            typing: None,
        }
    }

    fn save(&mut self, _: &Save, _: &mut Window, cx: &mut Context<Self>) {
        match write(&self.path, self.editor.read(cx).text()) {
            Ok(()) => eprintln!("saved {}", self.path.display()),
            Err(error) => eprintln!("couldn't save {}: {error}", self.path.display()),
        }
    }
}

impl Render for Document {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        self.report_keys(window, cx);
        if let Some(requested) = self.requested.take() {
            // The first callback runs just before the frame with the text is presented, the second
            // at the refresh that picks it up, and the third when that refresh is on screen.
            let document = cx.entity();
            window.on_next_frame(move |window, _| {
                window.on_next_frame(move |window, _| {
                    window.on_next_frame(move |window, cx| {
                        log_first_text(requested);
                        document.update(cx, |document, cx| document.start_typing(window, cx));
                    });
                });
            });
        }
        div()
            .size_full()
            .on_action(cx.listener(Self::save))
            .child(Editor::new(&self.editor).size_full().bordered(false))
    }
}

/// Writes a new file and swaps it in, so a failed save leaves the old file alone.
fn write(path: &Path, text: &component::input::Rope) -> io::Result<()> {
    let path = fs::canonicalize(path)?;
    let mut name = path.file_name().unwrap_or_default().to_owned();
    name.push(format!(".skyed-{}", std::process::id()));
    let new = path.with_file_name(name);
    let saved = fs::File::create_new(&new).and_then(|file| {
        let mut file = io::BufWriter::new(file);
        text.write_to(&mut file)?;
        // Dropping the writer would hide an error in its last write.
        let file = file.into_inner()?;
        file.set_permissions(fs::metadata(&path)?.permissions())?;
        file.sync_all()?;
        fs::rename(&new, &path)
    });
    if saved.is_err() {
        let _ = fs::remove_file(&new);
    }
    saved
}

/// The clock that bench uses, in nanoseconds.
fn now() -> i64 {
    let mut now = libc::timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    // SAFETY: `now` is valid for writes, and macOS always has this clock.
    unsafe { libc::clock_gettime(libc::CLOCK_UPTIME_RAW, &mut now) };
    now.tv_sec * 1_000_000_000 + now.tv_nsec
}

fn log_first_text(requested: Instant) {
    let now = now();
    eprintln!("first text after {} ms", requested.elapsed().as_millis());
    // See bench/README.md.
    if let Some(path) = std::env::var_os("SKYED_BENCH_FIRST_TEXT") {
        // Renamed into place, so bench never reads half a number.
        let part = PathBuf::from(&path).with_extension("part");
        if let Err(error) =
            fs::write(&part, format!("{now}\n")).and_then(|()| fs::rename(&part, &path))
        {
            eprintln!("couldn't report the first text: {error}");
        }
    }
}

fn open(path: PathBuf, requested: Instant, cx: &mut App) {
    let text = match fs::read_to_string(&path) {
        Ok(text) => text,
        Err(error) => return eprintln!("couldn't open {}: {error}", path.display()),
    };
    let options = WindowOptions {
        window_bounds: Some(WindowBounds::centered(None, size(px(900.), px(700.)), cx)),
        titlebar: Some(TitlebarOptions {
            title: path
                .file_name()
                .map(|name| name.display().to_string().into()),
            ..Default::default()
        }),
        ..Default::default()
    };
    open_window(options, cx, move |window, cx| {
        cx.new(|cx| Document::new(path, text, requested, window, cx))
    })
    .detach_and_log_err(cx);
}

fn main() {
    let started = Instant::now();
    // `open` sends files as URLs. Running the binary directly passes them as arguments.
    let (sender, mut urls) = mpsc::unbounded::<(Vec<String>, Instant)>();
    let application = application().with_quit_mode(QuitMode::LastWindowClosed);
    let mut requested = (std::env::args_os().len() == 1).then_some(started);
    application.on_open_urls(move |urls| {
        let _ = sender.unbounded_send((urls, requested.take().unwrap_or_else(Instant::now)));
    });
    application.run(move |cx| {
        init(cx);
        // Every blink redraws the window, which keeps about 225 MB of GPU memory from being freed.
        Theme::update(cx, |theme| theme.cursor_blink = CursorBlink::steady());
        cx.bind_keys([
            KeyBinding::new("cmd-s", Save, None),
            KeyBinding::new("cmd-q", Quit, None),
        ]);
        cx.on_action(|_: &Quit, cx| cx.quit());
        cx.set_menus([
            Menu::new("Skyed").items([MenuItem::action("Quit", Quit)]),
            Menu::new("File").items([MenuItem::action("Save", Save)]),
        ]);
        cx.activate(true);
        for path in std::env::args_os().skip(1) {
            open(path.into(), started, cx);
        }
        cx.spawn(async move |cx| {
            while let Some((urls, requested)) = urls.next().await {
                for url in urls {
                    match url::Url::parse(&url).map(|url| url.to_file_path()) {
                        Ok(Ok(path)) => cx.update(|cx| open(path, requested, cx)),
                        _ => eprintln!("not a file: {url}"),
                    }
                }
            }
        })
        .detach();
    });
}
