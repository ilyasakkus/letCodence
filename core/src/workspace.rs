use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::RwLock;

use ignore::WalkBuilder;
use nucleo_matcher::pattern::{CaseMatching, Normalization, Pattern};
use nucleo_matcher::{Config, Matcher, Utf32Str};
use regex::RegexBuilder;

use crate::syntax::detect_language_id;

/// File or directory entry in the Project Explorer tree.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FileNode {
    pub name: String,
    pub path: String,
    pub relative_path: String,
    pub is_dir: bool,
    pub language_id: String,
    pub git_status: String,
}

/// Fuzzy match item returned by `Go to File` (`⌘⇧O`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FuzzyFileMatch {
    pub name: String,
    pub path: String,
    pub relative_path: String,
    pub language_id: String,
    pub score: u32,
}

/// Full-text / regex match returned by `Find in Files` (`⌘⇧F`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SearchMatch {
    pub path: String,
    pub relative_path: String,
    pub line_number: u32,
    pub column: u32,
    pub line_preview: String,
}

/// Result of running a workspace shell/build command.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct CommandOutput {
    pub exit_code: i32,
    pub stdout: String,
    pub stderr: String,
}

/// A modified, staged, or untracked file reported by Git.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GitFileChange {
    pub path: String,
    pub relative_path: String,
    pub status: String,
    pub is_staged: bool,
}

/// A commit entry from `git log`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GitCommitEntry {
    pub short_hash: String,
    pub author: String,
    pub relative_time: String,
    pub subject: String,
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum WorkspaceError {
    #[error("Workspace directory does not exist: {path}")]
    InvalidRoot { path: String },

    #[error("macOS denied read access to '{path}'. Please select the folder via Open Folder (⌘O) to grant access.")]
    PermissionDenied { path: String },

    #[error("I/O error: {message}")]
    IoError { message: String },

    #[error("Git error: {message}")]
    GitError { message: String },

    #[error("Invalid search pattern: {message}")]
    InvalidPattern { message: String },

    #[error("Internal workspace lock poisoned")]
    LockPoisoned,
}

struct IndexedEntry {
    name: String,
    path: String,
    relative_path: String,
    language_id: String,
}

struct WorkspaceState {
    root: PathBuf,
    indexed_files: Vec<IndexedEntry>,
    git_statuses: HashMap<String, String>,
    git_branch: String,
    has_git_repo: bool,
}

fn enriched_system_path() -> String {
    let home = std::env::var("HOME").unwrap_or_default();
    let current = std::env::var("PATH").unwrap_or_default();
    format!("{home}/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:{current}")
}

fn git_cmd(root: &Path) -> Command {
    let mut cmd = Command::new("git");
    cmd.current_dir(root).env("PATH", enriched_system_path());
    cmd
}

/// Manages a real project directory on disk: directory listing, `.gitignore`-aware indexing,
/// `nucleo` fuzzy file navigation, multi-file regex search, full Git operations, and task execution.
#[derive(uniffi::Object)]
pub struct IdeWorkspace {
    state: RwLock<WorkspaceState>,
}

#[uniffi::export]
impl IdeWorkspace {
    #[uniffi::constructor]
    pub fn open(root_path: String) -> Result<Self, WorkspaceError> {
        // IMPORTANT: Do NOT call `fs::canonicalize` here! On macOS, selecting a subfolder inside
        // ~/Documents or ~/Desktop via NSOpenPanel grants Powerbox access to that subfolder, NOT its
        // parent directories — `realpath()` fails with EPERM when stat-ing parent folders.
        let trimmed = root_path.trim();
        let normalized = if trimmed.len() > 1 {
            trimmed.trim_end_matches('/')
        } else {
            trimmed
        };
        let root_buf = PathBuf::from(normalized);

        let meta = fs::metadata(&root_buf).map_err(|e| {
            if e.kind() == std::io::ErrorKind::PermissionDenied {
                WorkspaceError::PermissionDenied {
                    path: root_path.clone(),
                }
            } else {
                WorkspaceError::InvalidRoot {
                    path: root_path.clone(),
                }
            }
        })?;

        if !meta.is_dir() {
            return Err(WorkspaceError::InvalidRoot { path: root_path });
        }

        // Verify directory contents are actually readable under macOS TCC
        if let Err(e) = fs::read_dir(&root_buf) {
            if e.kind() == std::io::ErrorKind::PermissionDenied {
                return Err(WorkspaceError::PermissionDenied { path: root_path });
            }
            return Err(WorkspaceError::IoError {
                message: e.to_string(),
            });
        }

        let has_git = root_buf.join(".git").exists() || check_is_git_repo(&root_buf);
        let initial_branch = if has_git {
            read_git_branch(&root_buf)
        } else {
            String::new()
        };

        // Return immediately (< 1ms) so the UI renders top-level folders right away;
        // full recursive indexing & git status run asynchronously via `refresh_index()`.
        let ws = Self {
            state: RwLock::new(WorkspaceState {
                root: root_buf,
                indexed_files: Vec::new(),
                git_statuses: HashMap::new(),
                git_branch: initial_branch,
                has_git_repo: has_git,
            }),
        };
        Ok(ws)
    }

    pub fn root_path(&self) -> String {
        self.state
            .read()
            .map(|s| s.root.to_string_lossy().to_string())
            .unwrap_or_default()
    }

    pub fn project_name(&self) -> String {
        self.state
            .read()
            .ok()
            .and_then(|s| {
                s.root
                    .file_name()
                    .map(|n| n.to_string_lossy().to_string())
            })
            .filter(|n| !n.is_empty())
            .unwrap_or_else(|| "Workspace".into())
    }

    pub fn indexed_file_count(&self) -> u32 {
        self.state
            .read()
            .map(|s| s.indexed_files.len() as u32)
            .unwrap_or(0)
    }

    pub fn is_git_repo(&self) -> bool {
        self.state.read().map(|s| s.has_git_repo).unwrap_or(false)
    }

    pub fn git_branch(&self) -> String {
        self.state
            .read()
            .map(|s| s.git_branch.clone())
            .unwrap_or_default()
    }

    /// Re-indexes workspace files respecting `.gitignore` and refreshes Git status metadata.
    pub fn refresh_index(&self) -> Result<u32, WorkspaceError> {
        let root = {
            let guard = self.state.read().map_err(|_| WorkspaceError::LockPoisoned)?;
            guard.root.clone()
        };

        let mut files = Vec::with_capacity(512);
        let walker = WalkBuilder::new(&root)
            .hidden(false)
            .git_ignore(true)
            .git_global(false)
            .git_exclude(true)
            .max_depth(Some(12))
            .filter_entry(|entry| {
                let name = entry.file_name().to_str().unwrap_or("");
                !matches!(
                    name,
                    ".git"
                        | ".DS_Store"
                        | "target"
                        | ".build"
                        | ".swiftpm"
                        | "node_modules"
                        | "DerivedData"
                        | "Pods"
                        | ".gradle"
                        | ".dart_tool"
                        | ".next"
                        | ".nuxt"
                        | ".turbo"
                        | "venv"
                        | ".venv"
                        | "__pycache__"
                        | "dist"
                        | "coverage"
                        | "vendor"
                )
            })
            .build();

        for result in walker {
            let Ok(entry) = result else { continue };
            if !entry.file_type().map(|ft| ft.is_file()).unwrap_or(false) {
                continue;
            }
            let abs_path = entry.path();
            let full_str = abs_path.to_string_lossy().to_string();
            let rel_str = abs_path
                .strip_prefix(&root)
                .unwrap_or(abs_path)
                .to_string_lossy()
                .to_string();
            let name = abs_path
                .file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_default();
            let language_id = detect_language_id(&full_str).to_string();

            files.push(IndexedEntry {
                name,
                path: full_str,
                relative_path: rel_str,
                language_id,
            });

            if files.len() >= 25_000 {
                break;
            }
        }

        files.sort_by(|a, b| a.relative_path.cmp(&b.relative_path));

        let has_git = check_is_git_repo(&root);
        let branch = if has_git { read_git_branch(&root) } else { String::new() };
        let git_statuses = if has_git { read_git_statuses(&root) } else { HashMap::new() };

        let count = files.len() as u32;
        let mut guard = self.state.write().map_err(|_| WorkspaceError::LockPoisoned)?;
        guard.indexed_files = files;
        guard.has_git_repo = has_git;
        guard.git_branch = branch;
        guard.git_statuses = git_statuses;

        Ok(count)
    }

    /// Lists direct children of `dir_path` (sorted directories first, then case-insensitive name).
    pub fn list_directory(&self, dir_path: String) -> Result<Vec<FileNode>, WorkspaceError> {
        let (root, git_statuses) = {
            let guard = self.state.read().map_err(|_| WorkspaceError::LockPoisoned)?;
            (guard.root.clone(), guard.git_statuses.clone())
        };

        let target = if dir_path.trim().is_empty() {
            root.clone()
        } else {
            PathBuf::from(&dir_path)
        };

        let entries = fs::read_dir(&target).map_err(|e| WorkspaceError::IoError {
            message: format!("{}: {}", target.display(), e),
        })?;

        let mut nodes = Vec::new();
        for entry_res in entries {
            let Ok(entry) = entry_res else { continue };
            let name = entry.file_name().to_string_lossy().to_string();
            if matches!(name.as_str(), ".git" | ".DS_Store") {
                continue;
            }

            let path_buf = entry.path();
            let is_dir = entry.file_type().map(|t| t.is_dir()).unwrap_or(false);
            let full_path = path_buf.to_string_lossy().to_string();
            let rel_path = path_buf
                .strip_prefix(&root)
                .unwrap_or(&path_buf)
                .to_string_lossy()
                .to_string();

            let language_id = if is_dir {
                "folder".to_string()
            } else {
                detect_language_id(&full_path).to_string()
            };

            let git_status = if is_dir {
                let prefix = format!("{rel_path}/");
                if git_statuses.keys().any(|k| k.starts_with(&prefix)) {
                    "M".to_string()
                } else {
                    String::new()
                }
            } else {
                git_statuses.get(&rel_path).cloned().unwrap_or_default()
            };

            nodes.push(FileNode {
                name,
                path: full_path,
                relative_path: rel_path,
                is_dir,
                language_id,
                git_status,
            });
        }

        nodes.sort_by(|a, b| match (a.is_dir, b.is_dir) {
            (true, false) => std::cmp::Ordering::Less,
            (false, true) => std::cmp::Ordering::Greater,
            _ => a.name.to_lowercase().cmp(&b.name.to_lowercase()),
        });

        Ok(nodes)
    }

    // MARK: - Git Integration

    /// Initializes a new Git repository (`git init -b main`) in the workspace root.
    pub fn git_init(&self) -> Result<String, WorkspaceError> {
        let root = self.root_buf()?;
        let out = git_cmd(&root)
            .args(["init", "-b", "main"])
            .output()
            .or_else(|_| git_cmd(&root).arg("init").output())
            .map_err(|e| WorkspaceError::GitError {
                message: e.to_string(),
            })?;

        if !out.status.success() {
            return Err(WorkspaceError::GitError {
                message: String::from_utf8_lossy(&out.stderr).trim().to_string(),
            });
        }
        let _ = self.refresh_index();
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    }

    /// Returns detailed staged and unstaged file changes from `git status --porcelain=v1`.
    pub fn git_changed_files(&self) -> Vec<GitFileChange> {
        let Ok(root) = self.root_buf() else {
            return Vec::new();
        };
        let Ok(out) = git_cmd(&root)
            .args(["status", "--porcelain=v1", "-unormal"])
            .output()
        else {
            return Vec::new();
        };
        if !out.status.success() {
            return Vec::new();
        }

        let mut changes = Vec::new();
        let stdout = String::from_utf8_lossy(&out.stdout);
        for line in stdout.lines() {
            if line.len() < 4 {
                continue;
            }
            let bytes = line.as_bytes();
            let idx_char = bytes[0] as char;
            let wt_char = bytes[1] as char;
            let raw_rel = line[3..].trim();
            let rel = if let Some((_, after_arrow)) = raw_rel.split_once(" -> ") {
                after_arrow.trim_matches('"').to_string()
            } else {
                raw_rel.trim_matches('"').to_string()
            };
            let abs = root.join(&rel).to_string_lossy().to_string();

            if idx_char == '?' && wt_char == '?' {
                changes.push(GitFileChange {
                    path: abs,
                    relative_path: rel,
                    status: "U".into(),
                    is_staged: false,
                });
                continue;
            }

            if idx_char != ' ' && idx_char != '?' {
                changes.push(GitFileChange {
                    path: abs.clone(),
                    relative_path: rel.clone(),
                    status: idx_char.to_string(),
                    is_staged: true,
                });
            }

            if wt_char != ' ' && wt_char != '?' {
                changes.push(GitFileChange {
                    path: abs,
                    relative_path: rel,
                    status: wt_char.to_string(),
                    is_staged: false,
                });
            }
        }
        changes
    }

    /// Computes unified diff for `relative_path` (supports staged, unstaged, and untracked files).
    pub fn git_diff_file(&self, relative_path: String, is_staged: bool) -> String {
        let Ok(root) = self.root_buf() else {
            return String::new();
        };

        let mut args = vec!["diff"];
        if is_staged {
            args.push("--staged");
        }
        args.push("--");
        args.push(&relative_path);

        if let Ok(out) = git_cmd(&root).args(&args).output() {
            let diff = String::from_utf8_lossy(&out.stdout).to_string();
            if !diff.trim().is_empty() {
                return diff;
            }
        }

        // Fallback for untracked new files: render clean `+` diff preview
        let full = root.join(&relative_path);
        if let Ok(content) = fs::read_to_string(&full) {
            let mut preview = format!("--- /dev/null\n+++ b/{relative_path}\n");
            for line in content.lines().take(300) {
                preview.push('+');
                preview.push_str(line);
                preview.push('\n');
            }
            return preview;
        }

        String::new()
    }

    pub fn git_stage_file(&self, relative_path: String) -> Result<(), WorkspaceError> {
        let root = self.root_buf()?;
        let out = git_cmd(&root)
            .args(["add", "--", &relative_path])
            .output()
            .map_err(|e| WorkspaceError::GitError {
                message: e.to_string(),
            })?;
        if !out.status.success() {
            return Err(WorkspaceError::GitError {
                message: String::from_utf8_lossy(&out.stderr).trim().to_string(),
            });
        }
        let _ = self.refresh_index();
        Ok(())
    }

    pub fn git_unstage_file(&self, relative_path: String) -> Result<(), WorkspaceError> {
        let root = self.root_buf()?;
        let out = git_cmd(&root)
            .args(["restore", "--staged", "--", &relative_path])
            .output()
            .or_else(|_| git_cmd(&root).args(["reset", "HEAD", "--", &relative_path]).output())
            .map_err(|e| WorkspaceError::GitError {
                message: e.to_string(),
            })?;
        if !out.status.success() {
            return Err(WorkspaceError::GitError {
                message: String::from_utf8_lossy(&out.stderr).trim().to_string(),
            });
        }
        let _ = self.refresh_index();
        Ok(())
    }

    pub fn git_stage_all(&self) -> Result<(), WorkspaceError> {
        let root = self.root_buf()?;
        let out = git_cmd(&root)
            .args(["add", "-A"])
            .output()
            .map_err(|e| WorkspaceError::GitError {
                message: e.to_string(),
            })?;
        if !out.status.success() {
            return Err(WorkspaceError::GitError {
                message: String::from_utf8_lossy(&out.stderr).trim().to_string(),
            });
        }
        let _ = self.refresh_index();
        Ok(())
    }

    pub fn git_commit(&self, message: String) -> Result<String, WorkspaceError> {
        let trimmed = message.trim();
        if trimmed.is_empty() {
            return Err(WorkspaceError::GitError {
                message: "Commit message cannot be empty".into(),
            });
        }
        let root = self.root_buf()?;
        let out = git_cmd(&root)
            .args(["commit", "-m", trimmed])
            .output()
            .map_err(|e| WorkspaceError::GitError {
                message: e.to_string(),
            })?;
        if !out.status.success() {
            let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
            let stdout = String::from_utf8_lossy(&out.stdout).trim().to_string();
            return Err(WorkspaceError::GitError {
                message: if stderr.is_empty() { stdout } else { stderr },
            });
        }
        let _ = self.refresh_index();
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    }

    pub fn git_recent_commits(&self, limit: u32) -> Vec<GitCommitEntry> {
        let Ok(root) = self.root_buf() else {
            return Vec::new();
        };
        let cap = limit.clamp(1, 50).to_string();
        let Ok(out) = git_cmd(&root)
            .args(["log", "-n", &cap, "--pretty=format:%h\t%an\t%cr\t%s"])
            .output()
        else {
            return Vec::new();
        };
        if !out.status.success() {
            return Vec::new();
        }

        String::from_utf8_lossy(&out.stdout)
            .lines()
            .filter_map(|line| {
                let mut parts = line.splitn(4, '\t');
                Some(GitCommitEntry {
                    short_hash: parts.next()?.to_string(),
                    author: parts.next()?.to_string(),
                    relative_time: parts.next()?.to_string(),
                    subject: parts.next()?.to_string(),
                })
            })
            .collect()
    }

    // MARK: - Search & File Creation

    pub fn fuzzy_find_files(&self, query: String, limit: u32) -> Vec<FuzzyFileMatch> {
        let Ok(guard) = self.state.read() else {
            return Vec::new();
        };
        let cap = (limit as usize).clamp(1, 200);
        let trimmed = query.trim();

        if trimmed.is_empty() {
            return guard
                .indexed_files
                .iter()
                .take(cap)
                .map(|f| FuzzyFileMatch {
                    name: f.name.clone(),
                    path: f.path.clone(),
                    relative_path: f.relative_path.clone(),
                    language_id: f.language_id.clone(),
                    score: 0,
                })
                .collect();
        }

        let mut matcher = Matcher::new(Config::DEFAULT.match_paths());
        let pattern = Pattern::parse(trimmed, CaseMatching::Smart, Normalization::Smart);
        let mut char_buf = Vec::new();

        let mut scored: Vec<FuzzyFileMatch> = guard
            .indexed_files
            .iter()
            .filter_map(|f| {
                char_buf.clear();
                let haystack = Utf32Str::new(&f.relative_path, &mut char_buf);
                let score = pattern.score(haystack, &mut matcher)?;
                Some(FuzzyFileMatch {
                    name: f.name.clone(),
                    path: f.path.clone(),
                    relative_path: f.relative_path.clone(),
                    language_id: f.language_id.clone(),
                    score,
                })
            })
            .collect();

        scored.sort_by(|a, b| {
            b.score
                .cmp(&a.score)
                .then_with(|| a.relative_path.len().cmp(&b.relative_path.len()))
        });
        scored.truncate(cap);
        scored
    }

    pub fn search_in_files(
        &self,
        query: String,
        case_sensitive: bool,
        use_regex: bool,
        max_results: u32,
    ) -> Result<Vec<SearchMatch>, WorkspaceError> {
        if query.is_empty() {
            return Ok(Vec::new());
        }

        let pattern_str = if use_regex {
            query
        } else {
            regex::escape(&query)
        };

        let regex = RegexBuilder::new(&pattern_str)
            .case_insensitive(!case_sensitive)
            .build()
            .map_err(|e| WorkspaceError::InvalidPattern {
                message: e.to_string(),
            })?;

        let files: Vec<(String, String)> = {
            let guard = self.state.read().map_err(|_| WorkspaceError::LockPoisoned)?;
            guard
                .indexed_files
                .iter()
                .map(|f| (f.path.clone(), f.relative_path.clone()))
                .collect()
        };

        let limit = (max_results as usize).clamp(1, 1000);
        let mut results = Vec::new();

        for (abs_path, rel_path) in files {
            let Ok(meta) = fs::metadata(&abs_path) else {
                continue;
            };
            if meta.len() > 2 * 1024 * 1024 {
                continue;
            }
            let Ok(content) = fs::read_to_string(&abs_path) else {
                continue;
            };

            for (idx, line) in content.lines().enumerate() {
                if let Some(m) = regex.find(line) {
                    let preview: String = line.trim().chars().take(160).collect();
                    results.push(SearchMatch {
                        path: abs_path.clone(),
                        relative_path: rel_path.clone(),
                        line_number: (idx + 1) as u32,
                        column: (m.start() + 1) as u32,
                    line_preview: preview,
                    });
                    if results.len() >= limit {
                        return Ok(results);
                    }
                }
            }
        }

        Ok(results)
    }

    pub fn create_file(&self, path: String, initial_content: String) -> Result<(), WorkspaceError> {
        if let Some(parent) = Path::new(&path).parent() {
            fs::create_dir_all(parent).map_err(|e| WorkspaceError::IoError {
                message: e.to_string(),
            })?;
        }
        fs::write(&path, initial_content).map_err(|e| WorkspaceError::IoError {
            message: e.to_string(),
        })?;
        let _ = self.refresh_index();
        Ok(())
    }

    pub fn create_directory(&self, path: String) -> Result<(), WorkspaceError> {
        fs::create_dir_all(&path).map_err(|e| WorkspaceError::IoError {
            message: e.to_string(),
        })?;
        Ok(())
    }

    /// Runs a login shell command (`zsh -l -c`) in the workspace root directory.
    pub fn run_command(&self, command_line: String) -> Result<CommandOutput, WorkspaceError> {
        let root = self.root_buf()?;

        let output = Command::new("/bin/zsh")
            .args(["-l", "-c", &command_line])
            .current_dir(&root)
            .env("PATH", enriched_system_path())
            .output()
            .map_err(|e| WorkspaceError::IoError {
                message: e.to_string(),
            })?;

        let _ = self.refresh_index();

        Ok(CommandOutput {
            exit_code: output.status.code().unwrap_or(-1),
            stdout: String::from_utf8_lossy(&output.stdout).to_string(),
            stderr: String::from_utf8_lossy(&output.stderr).to_string(),
        })
    }
}

impl IdeWorkspace {
    fn root_buf(&self) -> Result<PathBuf, WorkspaceError> {
        let guard = self.state.read().map_err(|_| WorkspaceError::LockPoisoned)?;
        Ok(guard.root.clone())
    }
}

fn check_is_git_repo(root: &Path) -> bool {
    if root.join(".git").exists() {
        return true;
    }
    git_cmd(root)
        .args(["rev-parse", "--is-inside-work-tree"])
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

fn read_git_branch(root: &Path) -> String {
    if let Ok(out) = git_cmd(root)
        .args(["symbolic-ref", "--short", "HEAD"])
        .output()
    {
        if out.status.success() {
            let b = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if !b.is_empty() {
                return b;
            }
        }
    }

    let head_path = root.join(".git/HEAD");
    if let Ok(head) = fs::read_to_string(head_path) {
        let trimmed = head.trim();
        if let Some(rest) = trimmed.strip_prefix("ref: refs/heads/") {
            return rest.to_string();
        }
        return trimmed.chars().take(7).collect();
    }
    "HEAD".into()
}

fn read_git_statuses(root: &Path) -> HashMap<String, String> {
    let mut map = HashMap::new();
    let Ok(out) = git_cmd(root)
        .args(["status", "--porcelain=v1", "-unormal"])
        .output()
    else {
        return map;
    };
    if !out.status.success() {
        return map;
    }

    let stdout = String::from_utf8_lossy(&out.stdout);
    for line in stdout.lines() {
        if line.len() < 4 {
            continue;
        }
        let code = &line[..2];
        let raw_rel = line[3..].trim();
        let rel = if let Some((_, after)) = raw_rel.split_once(" -> ") {
            after.trim_matches('"').to_string()
        } else {
            raw_rel.trim_matches('"').to_string()
        };
        let badge = if code.contains('?') {
            "U"
        } else if code.contains('A') {
            "A"
        } else if code.contains('D') {
            "D"
        } else {
            "M"
        };
        map.insert(rel, badge.to_string());
    }
    map
}
