//! TRACE ONLY (never lands): each shell's bytes and the screen with its row
//! marks at every step of the drag.

use super::drag::*;
use super::*;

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

fn take(pane: &mut Pane, needle: Option<&[u8]>) -> Vec<u8> {
    let output = read_until_quiet(&mut pane.pty, needle, Duration::from_millis(150));
    pane.term.vt_write(&output);
    output
}

fn trace(setup: Option<Setup>) {
    let Some(setup) = setup else { return };
    let mut pane = Pane::start(&setup);
    eprintln!("TRACE {} start\n{}", setup.name, screen(&mut pane.term));
    let text = ":typed-short-line";
    pane.pty.write(text.as_bytes());
    let typed = take(&mut pane, Some(b"ort-line"));
    eprintln!("TRACE {} typed bytes {}\n{}", setup.name, esc(&typed), screen(&mut pane.term));
    for (c, r) in drag_sizes() {
        pane.pty.spawned.master.resize(pty_size((c, r))).unwrap();
        pane.term.resize(c, r, 8, 16).unwrap();
        let mut bytes = Vec::new();
        if let Ok(first) = pane.pty.recv_timeout(Duration::from_secs(2)) {
            pane.term.vt_write(&first);
            bytes = first;
            bytes.extend(take(&mut pane, None));
        }
        eprintln!(
            "TRACE {} -> {c}x{r} bytes {}\n{}",
            setup.name,
            esc(&bytes),
            screen(&mut pane.term)
        );
    }
    pane.pty.write_quietly(b"exit\r");
    drop(pane);
    let _ = fs::remove_dir_all(&setup.base);
}

#[test]
fn trace_drag_zsh_theme() {
    trace(zsh_theme_setup());
}

#[test]
fn trace_drag_zsh_plain() {
    trace(zsh_setup());
}

#[test]
fn trace_drag_zsh_p10k() {
    trace(zsh_powerlevel10k_setup());
}

#[test]
fn trace_drag_fish() {
    trace(fish_setup());
}
