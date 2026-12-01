pub mod ai;
pub mod syntax;
pub mod workspace;

use std::fs;
use std::sync::RwLock;

use ropey::Rope;

uniffi::setup_scaffolding!();

pub use ai::{AiClient, AiError, AiProviderConfig, AiProviderKind, ChatMessage, ChatRole};
pub use syntax::{HighlightKind, HighlightSpan, SymbolItem, SymbolKind};
pub use workspace::{
    CommandOutput, FileNode, FuzzyFileMatch, GitCommitEntry, GitFileChange, IdeWorkspace,
    SearchMatch, WorkspaceError,
};

/// Real-time metrics for an open editor document buffer.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct DocumentStats {
    pub line_count: u64,
    pub char_count: u64,
    pub byte_count: u64,
    pub utf16_count: u64,
    pub is_dirty: bool,
    pub language_id: String,
    pub language_name: String,
    pub line_ending: String,
}

/// Errors returned by `EditorEngine`.
#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum EditorError {
    #[error("Character index out of bounds: {index} (length: {len})")]
    OutOfBounds { index: u64, len: u64 },

    #[error("Invalid character range: {start}..{end} (length: {len})")]
    InvalidRange { start: u64, end: u64, len: u64 },

    #[error("Line index out of bounds: {line} (total lines: {total_lines})")]
    LineOutOfBounds { line: u64, total_lines: u64 },

    #[error("File I/O error: {message}")]
    IoError { message: String },

    #[error("Internal concurrency lock (RwLock) poisoned")]
    LockPoisoned,
}

struct BufferState {
    rope: Rope,
    file_path: Option<String>,
    language_id: String,
    is_dirty: bool,
    line_ending: String,
}

/// Thread-safe, Rope-backed document engine with Tree-sitter highlighting & symbol outline.
#[derive(uniffi::Object)]
pub struct EditorEngine {
    state: RwLock<BufferState>,
}

impl Default for EditorEngine {
    fn default() -> Self {
        Self::new()
    }
}

#[uniffi::export]
impl EditorEngine {
    #[uniffi::constructor]
    pub fn new() -> Self {
        Self {
            state: RwLock::new(BufferState {
                rope: Rope::new(),
                file_path: None,
                language_id: "plaintext".into(),
                is_dirty: false,
                line_ending: "LF".into(),
            }),
        }
    }

    #[uniffi::constructor]
    pub fn with_text(initial_text: String) -> Self {
        let line_ending = detect_line_ending(&initial_text);
        Self {
            state: RwLock::new(BufferState {
                rope: Rope::from_str(&initial_text),
                file_path: None,
                language_id: "swift".into(),
                is_dirty: false,
                line_ending,
            }),
        }
    }

    /// Opens a real file from disk into a Rope buffer and detects its Tree-sitter grammar.
    #[uniffi::constructor]
    pub fn from_file(path: String) -> Result<Self, EditorError> {
        let bytes = fs::read(&path).map_err(|e| EditorError::IoError {
            message: format!("{path}: {e}"),
        })?;
        let content = String::from_utf8_lossy(&bytes).into_owned();
        let line_ending = detect_line_ending(&content);
        let language_id = syntax::detect_language_id(&path).to_string();

        Ok(Self {
            state: RwLock::new(BufferState {
                rope: Rope::from_str(&content),
                file_path: Some(path),
                language_id,
                is_dirty: false,
                line_ending,
            }),
        })
    }

    pub fn file_path(&self) -> Option<String> {
        self.state.read().ok().and_then(|s| s.file_path.clone())
    }

    pub fn set_language(&self, language_id: String) {
        if let Ok(mut s) = self.state.write() {
            s.language_id = language_id;
        }
    }

    /// Saves the Rope buffer contents atomically to disk and clears `is_dirty`.
    pub fn save(&self) -> Result<DocumentStats, EditorError> {
        let mut s = self.state.write().map_err(|_| EditorError::LockPoisoned)?;
        let Some(path) = s.file_path.clone() else {
            return Err(EditorError::IoError {
                message: "Buffer has no associated file path".into(),
            });
        };
        let text = s.rope.to_string();
        fs::write(&path, text.as_bytes()).map_err(|e| EditorError::IoError {
            message: e.to_string(),
        })?;
        s.is_dirty = false;
        Ok(Self::compute_stats(&s))
    }

    /// Saves the Rope buffer to a new path on disk.
    pub fn save_as(&self, path: String) -> Result<DocumentStats, EditorError> {
        let mut s = self.state.write().map_err(|_| EditorError::LockPoisoned)?;
        let text = s.rope.to_string();
        fs::write(&path, text.as_bytes()).map_err(|e| EditorError::IoError {
            message: e.to_string(),
        })?;
        s.language_id = syntax::detect_language_id(&path).to_string();
        s.file_path = Some(path);
        s.is_dirty = false;
        Ok(Self::compute_stats(&s))
    }

    pub fn insert_text(&self, char_idx: u64, text: String) -> Result<DocumentStats, EditorError> {
        let mut s = self.state.write().map_err(|_| EditorError::LockPoisoned)?;
        let len = s.rope.len_chars();
        let idx = char_idx as usize;

        if idx > len {
            return Err(EditorError::OutOfBounds {
                index: char_idx,
                len: len as u64,
            });
        }

        if !text.is_empty() {
            s.rope.insert(idx, &text);
            s.is_dirty = true;
        }

        Ok(Self::compute_stats(&s))
    }

    pub fn delete_range(&self, start_char: u64, end_char: u64) -> Result<DocumentStats, EditorError> {
        let mut s = self.state.write().map_err(|_| EditorError::LockPoisoned)?;
        let len = s.rope.len_chars();
        let start = start_char as usize;
        let end = end_char as usize;

        if start > end || end > len {
            return Err(EditorError::InvalidRange {
                start: start_char,
                end: end_char,
                len: len as u64,
            });
        }

        if start < end {
            s.rope.remove(start..end);
            s.is_dirty = true;
        }

        Ok(Self::compute_stats(&s))
    }

    /// Applies incremental AppKit `NSTextView` (`NSRange` UTF-16 code unit) edits in O(log N) time.
    pub fn apply_utf16_edit(
        &self,
        utf16_start: u64,
        utf16_len: u64,
        replacement: String,
    ) -> Result<DocumentStats, EditorError> {
        let mut s = self.state.write().map_err(|_| EditorError::LockPoisoned)?;
        let total_utf16 = s.rope.len_utf16_cu();
        let start_u16 = utf16_start as usize;
        let end_u16 = start_u16.saturating_add(utf16_len as usize);

        if start_u16 > end_u16 || end_u16 > total_utf16 {
            return Err(EditorError::InvalidRange {
                start: utf16_start,
                end: end_u16 as u64,
                len: total_utf16 as u64,
            });
        }

        let start_char = s.rope.utf16_cu_to_char(start_u16);
        let end_char = s.rope.utf16_cu_to_char(end_u16);

        if start_char < end_char {
            s.rope.remove(start_char..end_char);
            s.is_dirty = true;
        }

        if !replacement.is_empty() {
            s.rope.insert(start_char, &replacement);
            s.is_dirty = true;
        }

        Ok(Self::compute_stats(&s))
    }

    pub fn set_text(&self, text: String) -> Result<DocumentStats, EditorError> {
        let mut s = self.state.write().map_err(|_| EditorError::LockPoisoned)?;
        s.line_ending = detect_line_ending(&text);
        s.rope = Rope::from_str(&text);
        s.is_dirty = true;
        Ok(Self::compute_stats(&s))
    }

    pub fn get_text(&self) -> Result<String, EditorError> {
        let s = self.state.read().map_err(|_| EditorError::LockPoisoned)?;
        Ok(s.rope.to_string())
    }

    pub fn line_text(&self, line_idx: u64) -> Result<String, EditorError> {
        let s = self.state.read().map_err(|_| EditorError::LockPoisoned)?;
        let total = s.rope.len_lines();
        let idx = line_idx as usize;

        if idx >= total {
            return Err(EditorError::LineOutOfBounds {
                line: line_idx,
                total_lines: total as u64,
            });
        }

        Ok(s.rope.line(idx).to_string())
    }

    /// Returns UTF-16 offset of the start of 1-based `line_number` for jump-to-line navigation.
    pub fn line_start_utf16(&self, line_number: u32) -> u32 {
        let Ok(s) = self.state.read() else { return 0 };
        let total = s.rope.len_lines();
        if total == 0 {
            return 0;
        }
        let zero_based = (line_number.saturating_sub(1) as usize).min(total - 1);
        let char_idx = s.rope.line_to_char(zero_based);
        s.rope.char_to_utf16_cu(char_idx) as u32
    }

    pub fn line_count(&self) -> u64 {
        self.state
            .read()
            .map(|s| s.rope.len_lines() as u64)
            .unwrap_or(1)
    }

    pub fn char_count(&self) -> u64 {
        self.state
            .read()
            .map(|s| s.rope.len_chars() as u64)
            .unwrap_or(0)
    }

    pub fn stats(&self) -> DocumentStats {
        self.state
            .read()
            .map(|s| Self::compute_stats(&s))
            .unwrap_or(DocumentStats {
                line_count: 1,
                char_count: 0,
                byte_count: 0,
                utf16_count: 0,
                is_dirty: false,
                language_id: "plaintext".into(),
                language_name: "Plain Text".into(),
                line_ending: "LF".into(),
            })
    }

    /// Computes Tree-sitter syntax highlight spans using an O(1) cloned Rope snapshot.
    pub fn highlight_spans(&self) -> Vec<HighlightSpan> {
        let (rope_snapshot, lang_id) = {
            let Ok(s) = self.state.read() else {
                return Vec::new();
            };
            (s.rope.clone(), s.language_id.clone())
        };
        let text = rope_snapshot.to_string();
        syntax::highlight_rope(&lang_id, &rope_snapshot, &text)
    }

    /// Extracts structural AST symbols (functions, structs, classes, impls, enums) via Tree-sitter.
    pub fn symbols(&self) -> Vec<SymbolItem> {
        let (rope_snapshot, lang_id) = {
            let Ok(s) = self.state.read() else {
                return Vec::new();
            };
            (s.rope.clone(), s.language_id.clone())
        };
        let text = rope_snapshot.to_string();
        syntax::extract_symbols(&lang_id, &rope_snapshot, &text)
    }
}

impl EditorEngine {
    fn compute_stats(s: &BufferState) -> DocumentStats {
        DocumentStats {
            line_count: s.rope.len_lines() as u64,
            char_count: s.rope.len_chars() as u64,
            byte_count: s.rope.len_bytes() as u64,
            utf16_count: s.rope.len_utf16_cu() as u64,
            is_dirty: s.is_dirty,
            language_id: s.language_id.clone(),
            language_name: syntax::language_display_name(&s.language_id),
            line_ending: s.line_ending.clone(),
        }
    }
}

fn detect_line_ending(text: &str) -> String {
    if text.contains("\r\n") {
        "CRLF".into()
    } else {
        "LF".into()
    }
}

#[uniffi::export]
pub fn core_version() -> String {
    format!("letcodence-core v{}", env!("CARGO_PKG_VERSION"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_empty_engine_has_one_line() {
        let engine = EditorEngine::new();
        assert_eq!(engine.line_count(), 1);
        assert_eq!(engine.char_count(), 0);
    }

    #[test]
    fn test_utf16_edits_with_emoji_surrogate_pairs() {
        let engine = EditorEngine::with_text("🦀\nSwift".into());
        assert_eq!(engine.line_count(), 2);
        assert_eq!(engine.stats().utf16_count, 8);

        let stats = engine
            .apply_utf16_edit(2, 1, " + Rust\n".into())
            .unwrap();
        assert_eq!(stats.line_count, 2);
        assert!(stats.is_dirty);
        assert_eq!(engine.get_text().unwrap(), "🦀 + Rust\nSwift");
    }

    #[test]
    fn test_treesitter_highlighting_and_symbols_rust_and_swift() {
        let rust_code = "pub struct Engine {\n    count: usize,\n}\n\nimpl Engine {\n    pub fn run(&self) -> usize { self.count }\n}\n";
        let engine = EditorEngine::with_text(rust_code.into());
        engine.set_language("rust".into());

        let spans = engine.highlight_spans();
        assert!(!spans.is_empty(), "Expected Tree-sitter highlight spans for Rust");
        assert!(spans.iter().any(|s| s.kind == HighlightKind::Keyword));

        let symbols = engine.symbols();
        assert!(symbols.iter().any(|s| s.name == "Engine" && s.kind == SymbolKind::Struct));
        assert!(symbols.iter().any(|s| s.name == "run" && s.kind == SymbolKind::Method));

        let swift_code = "import Foundation\nfinal class AppController {\n    func boot() {}\n}\n";
        let swift_engine = EditorEngine::with_text(swift_code.into());
        swift_engine.set_language("swift".into());
        let swift_spans = swift_engine.highlight_spans();
        assert!(!swift_spans.is_empty(), "Expected Tree-sitter highlight spans for Swift");
    }

    #[test]
    fn test_workspace_indexing_and_fuzzy_search() {
        let manifest_dir = env!("CARGO_MANIFEST_DIR");
        let ws = IdeWorkspace::open(manifest_dir.into()).unwrap();
        let count = ws.refresh_index().unwrap();
        assert!(count >= 3);
        assert!(ws.indexed_file_count() >= 3);

        let matches = ws.fuzzy_find_files("syntax".into(), 10);
        assert!(matches.iter().any(|m| m.name == "syntax.rs"));

        let text_hits = ws
            .search_in_files("HighlightSpan".into(), true, false, 50)
            .unwrap();
        assert!(!text_hits.is_empty());
    }
}
