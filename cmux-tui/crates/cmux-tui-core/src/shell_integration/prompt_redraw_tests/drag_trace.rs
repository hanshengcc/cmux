//! TRACE ONLY (never lands): one shell's bytes into two terminals, cmux's
//! (the clear waits for the shell) and the Ghostty app's (the clear runs at
//! the resize), through the same drags.

use super::drag::*;
use super::*;

const SHORT: &str = ":typed-short-line";
const LONG: &str = ":typed-long-line-0123456789abcdefghij0123456789abcdefghij0123456789";

fn esc(bytes: &[u8]) -> String {
    let mut out = String::new();
    for c in String::from_utf8_lossy(bytes).chars() {
        match c {
            '\x1b' => out.push_str("\\e"),
            '\r' => out.push_str("\\r"),
            '\n' => out.push_str("\\n"),
            '\x07' => out.push_str("\\a"),
            '\x08' => out.push_str("\\b"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\x{:02x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

fn screen(term: &mut ghostty_vt::Terminal) -> String {
    let marks = term.trace_row_marks();
    let cols = term.cols();
    let mut out = String::new();
    for (y, mark) in marks.iter().enumerate() {
        let text = term.selection_text((0, y as u16), (cols - 1, y as u16)).unwrap_or_default();
        out.push_str(&format!("  {y:02} {mark} |{text}\n"));
    }
    out.push_str(&format!(
        "  cursor {:?} scrollback {}\n",
        term.cursor_position(),
        term.scrollback_rows()
    ));
    out
}

fn joined(term: &mut ghostty_vt::Terminal) -> String {
    term.plain_text().unwrap().lines().map(str::trim_end).collect()
}

struct Two {
    pty: TestPty,
    cmux: ghostty_vt::Terminal,
    app: ghostty_vt::Terminal,
}

impl Two {
    fn feed(&mut self, bytes: &[u8]) {
        self.cmux.vt_write(bytes);
        self.app.vt_write(bytes);
    }

    fn read(&mut self, needle: Option<&[u8]>) -> Vec<u8> {
        let output = read_until_quiet(&mut self.pty, needle, Duration::from_millis(150));
        self.feed(&output);
        output
    }

    fn resize(&mut self, (c, r): (u16, u16)) -> Vec<u8> {
        self.pty.spawned.master.resize(pty_size((c, r))).unwrap();
        self.cmux.resize(c, r, 8, 16).unwrap();
        self.app.resize(c, r, 8, 16).unwrap();
        let mut bytes = Vec::new();
        if let Ok(first) = self.pty.recv_timeout(Duration::from_secs(2)) {
            self.feed(&first);
            bytes = first;
            bytes.extend(self.read(None));
        }
        bytes
    }
}

fn trace(setup: Option<Setup>, steps: bool) {
    let Some(setup) = setup else { return };
    let size = (40u16, 16u16);
    let mut command = cmux_pty::PtyCommand::new(&setup.launched.command[0]);
    command.args(setup.launched.command[1..].iter().cloned());
    command.env("TERM", "xterm-256color");
    command.cwd(&setup.cwd);
    for (key, value) in &setup.launched.env {
        command.env(key.clone(), value.clone());
    }
    let pty = TestPty::spawn(pty_size(size), command);
    let new = || {
        ghostty_vt::Terminal::new(size.0, size.1, 10_000_000, ghostty_vt::Callbacks::default())
            .unwrap()
    };
    let mut app = new();
    app.trace_set_waits(false).unwrap();
    let mut two = Two { pty, cmux: new(), app };
    two.read(Some(setup.ready));
    let name = setup.name;
    let mut drag = |two: &mut Two, when: &str, text: &str, steps: bool| {
        two.pty.write(text.as_bytes());
        two.read(Some(&text.as_bytes()[text.len() - 8..]));
        let before_cmux = joined(&mut two.cmux);
        let before_app = joined(&mut two.app);
        if steps {
            eprintln!("STEP {name} {when} {} start\n{}", text.len(), screen(&mut two.cmux));
        }
        for s in drag_sizes() {
            let bytes = two.resize(s);
            if steps {
                eprintln!(
                    "STEP {name} {when} -> {}x{} bytes {}\n-- cmux\n{}-- app\n{}",
                    s.0,
                    s.1,
                    esc(&bytes),
                    screen(&mut two.cmux),
                    screen(&mut two.app)
                );
            }
        }
        let after_cmux = joined(&mut two.cmux);
        let after_app = joined(&mut two.app);
        let verdict = |b: &str, a: &str| if a == b { "same" } else { "CHANGED" };
        eprintln!(
            "CMP {name} | {when} | {} | cmux {} | app {}",
            if text.len() > 20 { "long" } else { "short" },
            verdict(&before_cmux, &after_cmux),
            verdict(&before_app, &after_app)
        );
        if after_cmux != before_cmux || after_app != before_app {
            eprintln!(
                "DETAIL {name} {when}\nbefore(cmux): {before_cmux}\nafter(cmux):  {after_cmux}\nafter(app):   {after_app}\n-- cmux rows\n{}\n-- app rows\n{}",
                two.cmux.plain_text().unwrap(),
                two.app.plain_text().unwrap()
            );
        }
        two.pty.write(b"\x15");
        two.read(None);
    };
    drag(&mut two, "first prompt", SHORT, steps);
    drag(&mut two, "first prompt", LONG, false);
    two.pty.write(b"true\r");
    two.read(Some(setup.ready));
    drag(&mut two, "after a command", SHORT, steps);
    drag(&mut two, "after a command", LONG, false);
    two.pty.write_quietly(b"exit\r");
    drop(two);
    let _ = fs::remove_dir_all(&setup.base);
}

#[test]
fn trace_drag_zsh_plain() {
    trace(zsh_setup(), true);
}

#[test]
fn trace_drag_zsh_theme() {
    trace(zsh_theme_setup(), true);
}

#[test]
fn trace_drag_zsh_p10k() {
    trace(zsh_powerlevel10k_setup(), false);
}

#[test]
fn trace_drag_bash() {
    trace(bash_setup(), false);
}

#[test]
fn trace_drag_fish() {
    trace(fish_setup(), false);
}
