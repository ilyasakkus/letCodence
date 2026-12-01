use std::collections::HashMap;
use std::path::Path;
use std::sync::{Arc, LazyLock, RwLock};

use ropey::Rope;
use tree_sitter::{Language, Node, Parser};
use tree_sitter_highlight::{Highlight, HighlightConfiguration, HighlightEvent, Highlighter};

/// Semantic token category mapped to IDE theme colors on macOS.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum HighlightKind {
    Keyword,
    Function,
    Method,
    Type,
    String,
    Number,
    Boolean,
    Comment,
    Macro,
    Attribute,
    Property,
    Parameter,
    Constant,
    Operator,
    Tag,
}

/// UTF-16 code-unit highlight span ready for direct `NSRange` application in AppKit.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct HighlightSpan {
    pub utf16_start: u32,
    pub utf16_len: u32,
    pub kind: HighlightKind,
}

/// Structural AST symbol kinds for the Structure Tool Window and Breadcrumbs bar.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum SymbolKind {
    File,
    Module,
    Class,
    Struct,
    Enum,
    Interface,
    Impl,
    Function,
    Method,
    Property,
    Constant,
}

/// A structural symbol extracted from the Tree-sitter syntax tree.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SymbolItem {
    pub name: String,
    pub kind: SymbolKind,
    pub line: u32,
    pub end_line: u32,
    pub utf16_offset: u32,
    pub depth: u32,
}

const CAPTURE_DEFS: &[(&str, HighlightKind)] = &[
    ("attribute", HighlightKind::Attribute),
    ("boolean", HighlightKind::Boolean),
    ("comment", HighlightKind::Comment),
    ("comment.documentation", HighlightKind::Comment),
    ("constant", HighlightKind::Constant),
    ("constant.builtin", HighlightKind::Constant),
    ("constructor", HighlightKind::Type),
    ("escape", HighlightKind::Constant),
    ("float", HighlightKind::Number),
    ("function", HighlightKind::Function),
    ("function.builtin", HighlightKind::Function),
    ("function.macro", HighlightKind::Macro),
    ("function.method", HighlightKind::Method),
    ("function.special", HighlightKind::Macro),
    ("keyword", HighlightKind::Keyword),
    ("keyword.control", HighlightKind::Keyword),
    ("keyword.coroutine", HighlightKind::Keyword),
    ("keyword.function", HighlightKind::Keyword),
    ("keyword.import", HighlightKind::Keyword),
    ("keyword.modifier", HighlightKind::Keyword),
    ("keyword.operator", HighlightKind::Keyword),
    ("keyword.return", HighlightKind::Keyword),
    ("keyword.type", HighlightKind::Keyword),
    ("label", HighlightKind::Attribute),
    ("macro", HighlightKind::Macro),
    ("method", HighlightKind::Method),
    ("module", HighlightKind::Type),
    ("namespace", HighlightKind::Type),
    ("number", HighlightKind::Number),
    ("operator", HighlightKind::Operator),
    ("property", HighlightKind::Property),
    ("string", HighlightKind::String),
    ("string.escape", HighlightKind::Constant),
    ("string.regexp", HighlightKind::Constant),
    ("string.special", HighlightKind::String),
    ("string.special.key", HighlightKind::Property),
    ("tag", HighlightKind::Tag),
    ("type", HighlightKind::Type),
    ("type.builtin", HighlightKind::Type),
    ("type.definition", HighlightKind::Type),
    ("type.parameter", HighlightKind::Type),
    ("variable.builtin", HighlightKind::Keyword),
    ("variable.member", HighlightKind::Property),
    ("variable.parameter", HighlightKind::Parameter),
];

struct LangEntry {
    language: Language,
    config: HighlightConfiguration,
}

static LANG_CACHE: LazyLock<RwLock<HashMap<&'static str, Arc<LangEntry>>>> =
    LazyLock::new(|| RwLock::new(HashMap::new()));

fn get_lang_entry(lang_id: &str) -> Option<Arc<LangEntry>> {
    let canonical_id: &'static str = match lang_id {
        "rust" => "rust",
        "swift" => "swift",
        "python" => "python",
        "javascript" => "javascript",
        "typescript" => "typescript",
        "tsx" => "tsx",
        "json" => "json",
        "go" => "go",
        "java" => "java",
        "c" => "c",
        "cpp" => "cpp",
        "bash" => "bash",
        "toml" => "toml",
        "html" => "html",
        "css" => "css",
        "yaml" => "yaml",
        _ => return None,
    };

    if let Ok(cache) = LANG_CACHE.read() {
        if let Some(existing) = cache.get(canonical_id) {
            return Some(Arc::clone(existing));
        }
    }

    let built = build_lang_entry(canonical_id)?;
    let arc = Arc::new(built);
    if let Ok(mut cache) = LANG_CACHE.write() {
        cache.insert(canonical_id, Arc::clone(&arc));
    }
    Some(arc)
}

fn build_lang_entry(id: &'static str) -> Option<LangEntry> {
    let capture_names: Vec<&str> = CAPTURE_DEFS.iter().map(|(name, _)| *name).collect();
    let make = |lang: Language, highlights: &str| -> Option<LangEntry> {
        let mut cfg = HighlightConfiguration::new(lang.clone(), id, highlights, "", "").ok()?;
        cfg.configure(&capture_names);
        Some(LangEntry {
            language: lang,
            config: cfg,
        })
    };

    match id {
        "rust" => make(tree_sitter_rust::LANGUAGE.into(), tree_sitter_rust::HIGHLIGHTS_QUERY),
        "swift" => make(tree_sitter_swift::LANGUAGE.into(), tree_sitter_swift::HIGHLIGHTS_QUERY),
        "python" => make(tree_sitter_python::LANGUAGE.into(), tree_sitter_python::HIGHLIGHTS_QUERY),
        "javascript" => make(
            tree_sitter_javascript::LANGUAGE.into(),
            tree_sitter_javascript::HIGHLIGHT_QUERY,
        ),
        "typescript" => {
            let q = format!(
                "{}\n{}",
                tree_sitter_javascript::HIGHLIGHT_QUERY,
                tree_sitter_typescript::HIGHLIGHTS_QUERY
            );
            make(tree_sitter_typescript::LANGUAGE_TYPESCRIPT.into(), &q)
        }
        "tsx" => {
            let q = format!(
                "{}\n{}\n{}",
                tree_sitter_javascript::JSX_HIGHLIGHT_QUERY,
                tree_sitter_javascript::HIGHLIGHT_QUERY,
                tree_sitter_typescript::HIGHLIGHTS_QUERY
            );
            make(tree_sitter_typescript::LANGUAGE_TSX.into(), &q)
        }
        "json" => make(tree_sitter_json::LANGUAGE.into(), tree_sitter_json::HIGHLIGHTS_QUERY),
        "go" => make(tree_sitter_go::LANGUAGE.into(), tree_sitter_go::HIGHLIGHTS_QUERY),
        "java" => make(tree_sitter_java::LANGUAGE.into(), tree_sitter_java::HIGHLIGHTS_QUERY),
        "c" => make(tree_sitter_c::LANGUAGE.into(), tree_sitter_c::HIGHLIGHT_QUERY),
        "cpp" => {
            let q = format!(
                "{}\n{}",
                tree_sitter_c::HIGHLIGHT_QUERY,
                tree_sitter_cpp::HIGHLIGHT_QUERY
            );
            make(tree_sitter_cpp::LANGUAGE.into(), &q)
        }
        "bash" => make(tree_sitter_bash::LANGUAGE.into(), tree_sitter_bash::HIGHLIGHT_QUERY),
        "toml" => make(tree_sitter_toml_ng::LANGUAGE.into(), tree_sitter_toml_ng::HIGHLIGHTS_QUERY),
        "html" => make(tree_sitter_html::LANGUAGE.into(), tree_sitter_html::HIGHLIGHTS_QUERY),
        "css" => make(tree_sitter_css::LANGUAGE.into(), tree_sitter_css::HIGHLIGHTS_QUERY),
        "yaml" => make(tree_sitter_yaml::LANGUAGE.into(), tree_sitter_yaml::HIGHLIGHTS_QUERY),
        _ => None,
    }
}

/// Detects language identifier from file path or extension.
pub fn detect_language_id(path_str: &str) -> &'static str {
    let path = Path::new(path_str);
    let file_name = path
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();

    match file_name.as_str() {
        "cargo.toml" | "cargo.lock" | "uniffi.toml" => return "toml",
        "package.swift" => return "swift",
        "dockerfile" | "makefile" => return "bash",
        _ => {}
    }

    match path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase()
        .as_str()
    {
        "rs" => "rust",
        "swift" => "swift",
        "py" | "pyi" => "python",
        "js" | "mjs" | "cjs" => "javascript",
        "ts" | "mts" => "typescript",
        "tsx" | "jsx" => "tsx",
        "json" | "jsonc" => "json",
        "go" => "go",
        "java" => "java",
        "kt" | "kts" => "kotlin",
        "c" | "h" => "c",
        "cc" | "cpp" | "cxx" | "hpp" | "hh" => "cpp",
        "sh" | "bash" | "zsh" => "bash",
        "toml" => "toml",
        "html" | "htm" | "svg" | "xml" | "plist" => "html",
        "css" | "scss" => "css",
        "yml" | "yaml" => "yaml",
        "md" | "markdown" => "markdown",
        _ => "plaintext",
    }
}

/// Human-readable display label for status bar & tabs.
pub fn language_display_name(lang_id: &str) -> String {
    match lang_id {
        "rust" => "Rust".into(),
        "swift" => "Swift".into(),
        "python" => "Python".into(),
        "javascript" => "JavaScript".into(),
        "typescript" => "TypeScript".into(),
        "tsx" => "TSX".into(),
        "json" => "JSON".into(),
        "go" => "Go".into(),
        "java" => "Java".into(),
        "kotlin" => "Kotlin".into(),
        "c" => "C".into(),
        "cpp" => "C++".into(),
        "bash" => "Shell".into(),
        "toml" => "TOML".into(),
        "html" => "HTML/XML".into(),
        "css" => "CSS".into(),
        "yaml" => "YAML".into(),
        "markdown" => "Markdown".into(),
        _ => "Plain Text".into(),
    }
}

/// Computes Tree-sitter syntax highlight spans converted to UTF-16 code units.
pub fn highlight_rope(lang_id: &str, rope: &Rope, source: &str) -> Vec<HighlightSpan> {
    // Limit synchronous full-buffer highlight to files <= 512 KB for instant UI responsiveness
    if source.len() > 512 * 1024 {
        return Vec::new();
    }

    let Some(entry) = get_lang_entry(lang_id) else {
        return Vec::new();
    };

    let mut highlighter = Highlighter::new();
    let Ok(events) = highlighter.highlight(
        &entry.config,
        source.as_bytes(),
        None,
        None,
        |_| None,
    ) else {
        return Vec::new();
    };

    let total_bytes = rope.len_bytes();
    let mut stack: Vec<HighlightKind> = Vec::with_capacity(8);
    let mut spans: Vec<HighlightSpan> = Vec::with_capacity(256);

    for event in events {
        let Ok(ev) = event else { break };
        match ev {
            HighlightEvent::HighlightStart(Highlight(idx)) => {
                if let Some((_, kind)) = CAPTURE_DEFS.get(idx) {
                    stack.push(*kind);
                }
            }
            HighlightEvent::HighlightEnd => {
                stack.pop();
            }
            HighlightEvent::Source { start, end } => {
                if start >= end || end > total_bytes {
                    continue;
                }
                if let Some(&kind) = stack.last() {
                    let u16_start = byte_to_utf16(rope, start);
                    let u16_end = byte_to_utf16(rope, end);
                    let len = u16_end.saturating_sub(u16_start);
                    if len > 0 {
                        // Coalesce adjacent spans of identical kind
                        if let Some(last) = spans.last_mut() {
                            if last.kind == kind && last.utf16_start + last.utf16_len == u16_start {
                                last.utf16_len += len;
                                continue;
                            }
                        }
                        spans.push(HighlightSpan {
                            utf16_start: u16_start,
                            utf16_len: len,
                            kind,
                        });
                    }
                }
            }
        }
    }

    spans
}

/// Extracts structural outline symbols (structs, classes, enums, traits, functions, methods)
/// from the Tree-sitter AST for the Structure Tool Window and editor Breadcrumbs.
pub fn extract_symbols(lang_id: &str, rope: &Rope, source: &str) -> Vec<SymbolItem> {
    if source.len() > 512 * 1024 {
        return Vec::new();
    }

    let language: Language = if let Some(entry) = get_lang_entry(lang_id) {
        entry.language.clone()
    } else if lang_id == "kotlin" {
        tree_sitter_kotlin_ng::LANGUAGE.into()
    } else {
        return Vec::new();
    };

    let mut parser = Parser::new();
    if parser.set_language(&language).is_err() {
        return Vec::new();
    }

    let Some(tree) = parser.parse(source, None) else {
        return Vec::new();
    };

    let mut symbols = Vec::new();
    collect_nodes(tree.root_node(), source.as_bytes(), rope, 0, &mut symbols);
    symbols
}

#[inline]
fn byte_to_utf16(rope: &Rope, byte_idx: usize) -> u32 {
    let clamped = byte_idx.min(rope.len_bytes());
    let char_idx = rope.byte_to_char(clamped);
    rope.char_to_utf16_cu(char_idx) as u32
}

fn collect_nodes(
    node: Node,
    source: &[u8],
    rope: &Rope,
    depth: u32,
    out: &mut Vec<SymbolItem>,
) {
    if depth > 4 {
        return;
    }

    let maybe_kind = classify_symbol_node(node.kind(), depth);
    let next_depth = if let Some(sym_kind) = maybe_kind {
        if let Some(name) = extract_node_name(node, source) {
            let utf16_offset = byte_to_utf16(rope, node.start_byte());
            out.push(SymbolItem {
                name,
                kind: sym_kind,
                line: (node.start_position().row + 1) as u32,
                end_line: (node.end_position().row + 1) as u32,
                utf16_offset,
                depth,
            });
            depth + 1
        } else {
            depth
        }
    } else {
        depth
    };

    let mut cursor = node.walk();
    for child in node.named_children(&mut cursor) {
        collect_nodes(child, source, rope, next_depth, out);
    }
}

fn classify_symbol_node(kind: &str, depth: u32) -> Option<SymbolKind> {
    match kind {
        "mod_item" | "module" | "namespace_definition" | "package_header" => Some(SymbolKind::Module),
        "struct_item" | "struct_specifier" => Some(SymbolKind::Struct),
        "class_declaration" | "class_definition" | "class_specifier" | "object_declaration" => {
            Some(SymbolKind::Class)
        }
        "enum_item" | "enum_declaration" | "enum_specifier" => Some(SymbolKind::Enum),
        "trait_item" | "protocol_declaration" | "interface_declaration" => {
            Some(SymbolKind::Interface)
        }
        "impl_item" => Some(SymbolKind::Impl),
        "function_item" | "function_declaration" | "function_definition" => {
            if depth > 0 {
                Some(SymbolKind::Method)
            } else {
                Some(SymbolKind::Function)
            }
        }
        "method_declaration" | "method_definition" | "init_declaration" => Some(SymbolKind::Method),
        "const_item" | "static_item" => Some(SymbolKind::Constant),
        "property_declaration" | "field_declaration" if depth > 0 => Some(SymbolKind::Property),
        _ => None,
    }
}

fn extract_node_name(node: Node, source: &[u8]) -> Option<String> {
    // 1. Standard `name` or `type` field used by most Tree-sitter grammars
    for field in ["name", "type", "declarator"] {
        if let Some(child) = node.child_by_field_name(field) {
            if let Ok(txt) = child.utf8_text(source) {
                let first_line = txt.lines().next().unwrap_or("").trim();
                if !first_line.is_empty() && first_line.len() <= 80 {
                    return Some(first_line.to_string());
                }
            }
        }
    }

    // 2. Fallback: look for first identifier-like named child (e.g., Swift class_declaration / protocol_declaration)
    let mut cursor = node.walk();
    for child in node.named_children(&mut cursor) {
        let k = child.kind();
        if k.contains("identifier") || k == "simple_identifier" || k == "type_identifier" {
            if let Ok(txt) = child.utf8_text(source) {
                let clean = txt.trim();
                if !clean.is_empty() && clean.len() <= 80 {
                    return Some(clean.to_string());
                }
            }
        }
    }

    if node.kind() == "init_declaration" {
        return Some("init".to_string());
    }

    None
}
