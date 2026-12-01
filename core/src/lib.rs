pub mod ai;

use std::sync::RwLock;
use ropey::Rope;

uniffi::setup_scaffolding!();

pub use ai::{AiClient, AiError, AiProviderConfig, AiProviderKind, ChatMessage, ChatRole};

/// Metin tamponunun anlık istatistiklerini temsil eder.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct DocumentStats {
    pub line_count: u64,
    pub char_count: u64,
    pub byte_count: u64,
    pub utf16_count: u64,
}

/// Editör motorunda oluşabilecek hatalar.
#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum EditorError {
    #[error("Karakter indeksi sınırların dışında: {index} (toplam: {len})")]
    OutOfBounds { index: u64, len: u64 },

    #[error("Geçersiz karakter aralığı: {start}..{end} (toplam: {len})")]
    InvalidRange { start: u64, end: u64, len: u64 },

    #[error("Satır indeksi sınırların dışında: {line} (toplam satır: {total_lines})")]
    LineOutOfBounds { line: u64, total_lines: u64 },

    #[error("Dahili eşzamanlılık kilidi (RwLock) bozuldu")]
    LockPoisoned,
}

/// Rope veri yapısı üzerinde çalışan, thread-safe yüksek performanslı metin motoru.
///
/// UniFFI nesneleri Swift tarafına `Arc<EditorEngine>` olarak aktarıldığından,
/// iç durum `RwLock<Rope>` ile korunur. `Rope::clone()` O(1) yapısal paylaşım (structural sharing)
/// sağladığı için ileride eklenecek tree-sitter ve LSP görevleri ana iş parçacığını bloklamaz.
#[derive(uniffi::Object)]
pub struct EditorEngine {
    buffer: RwLock<Rope>,
}

impl Default for EditorEngine {
    fn default() -> Self {
        Self::new()
    }
}

#[uniffi::export]
impl EditorEngine {
    /// Boş bir metin tamponu ile yeni bir `EditorEngine` oluşturur.
    #[uniffi::constructor]
    pub fn new() -> Self {
        Self {
            buffer: RwLock::new(Rope::new()),
        }
    }

    /// Başlangıç metni ile yeni bir `EditorEngine` oluşturur.
    #[uniffi::constructor]
    pub fn with_text(initial_text: String) -> Self {
        Self {
            buffer: RwLock::new(Rope::from_str(&initial_text)),
        }
    }

    /// Belirtilen Unicode skaler (`char`) indeksine metin ekler ve güncel istatistikleri döndürür.
    pub fn insert_text(&self, char_idx: u64, text: String) -> Result<DocumentStats, EditorError> {
        let mut rope = self.buffer.write().map_err(|_| EditorError::LockPoisoned)?;
        let len = rope.len_chars();
        let idx = char_idx as usize;

        if idx > len {
            return Err(EditorError::OutOfBounds {
                index: char_idx,
                len: len as u64,
            });
        }

        if !text.is_empty() {
            rope.insert(idx, &text);
        }

        Ok(Self::compute_stats(&rope))
    }

    /// Belirtilen `[start_char, end_char)` aralığındaki metni siler ve güncel istatistikleri döndürür.
    pub fn delete_range(&self, start_char: u64, end_char: u64) -> Result<DocumentStats, EditorError> {
        let mut rope = self.buffer.write().map_err(|_| EditorError::LockPoisoned)?;
        let len = rope.len_chars();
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
            rope.remove(start..end);
        }

        Ok(Self::compute_stats(&rope))
    }

    /// AppKit `NSTextView` (`NSRange` UTF-16 kod birimi) değişikliklerini O(log N) sürede
    /// doğrudan Rope tamponuna uygular. Türkçe karakterler ve emoji surrogate çiftleriyle tam uyumludur.
    pub fn apply_utf16_edit(
        &self,
        utf16_start: u64,
        utf16_len: u64,
        replacement: String,
    ) -> Result<DocumentStats, EditorError> {
        let mut rope = self.buffer.write().map_err(|_| EditorError::LockPoisoned)?;
        let total_utf16 = rope.len_utf16_cu();
        let start_u16 = utf16_start as usize;
        let end_u16 = start_u16.saturating_add(utf16_len as usize);

        if start_u16 > end_u16 || end_u16 > total_utf16 {
            return Err(EditorError::InvalidRange {
                start: utf16_start,
                end: end_u16 as u64,
                len: total_utf16 as u64,
            });
        }

        let start_char = rope.utf16_cu_to_char(start_u16);
        let end_char = rope.utf16_cu_to_char(end_u16);

        if start_char < end_char {
            rope.remove(start_char..end_char);
        }

        if !replacement.is_empty() {
            rope.insert(start_char, &replacement);
        }

        Ok(Self::compute_stats(&rope))
    }

    /// Tüm tampon içeriğini yeni metinle değiştirir.
    pub fn set_text(&self, text: String) -> Result<DocumentStats, EditorError> {
        let mut rope = self.buffer.write().map_err(|_| EditorError::LockPoisoned)?;
        *rope = Rope::from_str(&text);
        Ok(Self::compute_stats(&rope))
    }

    /// Tampondaki tüm metni `String` olarak döndürür.
    pub fn get_text(&self) -> Result<String, EditorError> {
        let rope = self.buffer.read().map_err(|_| EditorError::LockPoisoned)?;
        Ok(rope.to_string())
    }

    /// Belirtilen sıfır tabanlı satırın içeriğini döndürür.
    pub fn line_text(&self, line_idx: u64) -> Result<String, EditorError> {
        let rope = self.buffer.read().map_err(|_| EditorError::LockPoisoned)?;
        let total = rope.len_lines();
        let idx = line_idx as usize;

        if idx >= total {
            return Err(EditorError::LineOutOfBounds {
                line: line_idx,
                total_lines: total as u64,
            });
        }

        Ok(rope.line(idx).to_string())
    }

    /// Toplam satır sayısını döndürür (boş tampon her zaman 1 satırdır).
    pub fn line_count(&self) -> u64 {
        self.buffer
            .read()
            .map(|r| r.len_lines() as u64)
            .unwrap_or(1)
    }

    /// Toplam Unicode skaler karakter sayısını döndürür.
    pub fn char_count(&self) -> u64 {
        self.buffer
            .read()
            .map(|r| r.len_chars() as u64)
            .unwrap_or(0)
    }

    /// Satır, karakter, bayt ve UTF-16 uzunluk istatistiklerini tek seferde döndürür.
    pub fn stats(&self) -> DocumentStats {
        self.buffer
            .read()
            .map(|r| Self::compute_stats(&r))
            .unwrap_or(DocumentStats {
                line_count: 1,
                char_count: 0,
                byte_count: 0,
                utf16_count: 0,
            })
    }
}

impl EditorEngine {
    fn compute_stats(rope: &Rope) -> DocumentStats {
        DocumentStats {
            line_count: rope.len_lines() as u64,
            char_count: rope.len_chars() as u64,
            byte_count: rope.len_bytes() as u64,
            utf16_count: rope.len_utf16_cu() as u64,
        }
    }
}

/// Rust çekirdek motorunun sürüm bilgisini döndürür.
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
    fn test_insert_and_delete_turkish_and_multiline() {
        let engine = EditorEngine::new();
        let stats = engine
            .insert_text(0, "Merhaba Dünya!\nLetCodence ğüşıöçİ\nÜçüncü satır".into())
            .unwrap();
        assert_eq!(stats.line_count, 3);

        // İlk satırı ("Merhaba Dünya!\n" -> 15 karakter) silelim
        let stats = engine.delete_range(0, 15).unwrap();
        assert_eq!(stats.line_count, 2);
        assert!(engine.get_text().unwrap().starts_with("LetCodence"));
    }

    #[test]
    fn test_utf16_edits_with_emoji_surrogate_pairs() {
        // "🦀" -> 1 Rust char, 2 UTF-16 code units, 4 UTF-8 bytes
        let engine = EditorEngine::with_text("🦀\nSwift".into());
        assert_eq!(engine.line_count(), 2);
        assert_eq!(engine.stats().utf16_count, 8); // 2 ("🦀") + 1 ("\n") + 5 ("Swift")

        // Emoji'den hemen sonraki "\n" karakterini (UTF-16 offset 2, len 1) " + Rust\n" ile değiştirelim
        let stats = engine
            .apply_utf16_edit(2, 1, " + Rust\n".into())
            .unwrap();
        assert_eq!(stats.line_count, 2);
        assert_eq!(engine.get_text().unwrap(), "🦀 + Rust\nSwift");
    }
}
