//! TRACE ONLY (never lands).
use super::*;

impl Terminal {
    #[doc(hidden)]
    pub fn trace_row_marks(&self) -> Vec<String> {
        (0..self.rows())
            .map(|y| {
                let s = match self.active_row_prompt_semantic(y) {
                    Some(sys::GHOSTTY_ROW_SEMANTIC_NONE) => "-",
                    Some(sys::GHOSTTY_ROW_SEMANTIC_PROMPT) => "P",
                    Some(sys::GHOSTTY_ROW_SEMANTIC_PROMPT_CONTINUATION) => "C",
                    Some(_) => "?",
                    None => "x",
                };
                let w = if self.active_row_wrap_continuation(y) == Some(true) { "w" } else { " " };
                format!("{s}{w}")
            })
            .collect()
    }

    /// The Ghostty app's prompt clear: at the resize, not at the shell's
    /// next byte (option 1028 off).
    #[doc(hidden)]
    pub fn trace_set_waits(&mut self, waits: bool) -> Result<()> {
        check(unsafe {
            sys::ghostty_terminal_set(
                self.raw,
                sys::GHOSTTY_TERMINAL_OPT_PROMPT_REDRAW_WAITS_FOR_SHELL,
                (&waits as *const bool).cast(),
            )
        })
    }
}
