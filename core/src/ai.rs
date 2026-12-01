use std::time::Duration;
use reqwest::Client;
use serde::{Deserialize, Serialize};

/// BYOK (Bring Your Own Key) mimarisinde desteklenen sağlayıcı türleri.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum AiProviderKind {
    /// OpenAI, OpenRouter, Groq, DeepSeek vb. `/v1/chat/completions` uyumlu uç noktalar.
    OpenAiCompatible,
    /// Yerel çalışan Ollama sunucusu (varsayılan: `http://localhost:11434/v1`).
    Ollama,
}

/// İstemci yapılandırması (API anahtarı cihazda/Keychain'de tutulup çalışma anında iletilir).
#[derive(Debug, Clone, uniffi::Record)]
pub struct AiProviderConfig {
    pub provider: AiProviderKind,
    pub base_url: String,
    pub api_key: Option<String>,
    pub model: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum ChatRole {
    System,
    User,
    Assistant,
}

#[derive(Debug, Clone, Serialize, Deserialize, uniffi::Record)]
pub struct ChatMessage {
    pub role: ChatRole,
    pub content: String,
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum AiError {
    #[error("Bu sağlayıcı için API anahtarı (BYOK) gereklidir")]
    MissingApiKey,

    #[error("Ağ hatası: {message}")]
    NetworkError { message: String },

    #[error("Sağlayıcı HTTP {status} hatası döndürdü: {body}")]
    ApiError { status: u16, body: String },

    #[error("Geçersiz yanıt formatı: {message}")]
    InvalidResponse { message: String },
}

#[derive(Serialize)]
struct OpenAiChatRequest<'a> {
    model: &'a str,
    messages: &'a [ChatMessage],
    stream: bool,
}

#[derive(Deserialize)]
struct OpenAiChatResponse {
    choices: Vec<OpenAiChoice>,
}

#[derive(Deserialize)]
struct OpenAiChoice {
    message: ChatMessage,
}

/// BYOK AI istemcisi. Hem yerel Ollama hem de OpenAI uyumlu bulut uç noktalarıyla konuşur.
#[derive(uniffi::Object)]
pub struct AiClient {
    config: AiProviderConfig,
    http: Client,
}

#[uniffi::export(async_runtime = "tokio")]
impl AiClient {
    #[uniffi::constructor]
    pub fn new(config: AiProviderConfig) -> Result<Self, AiError> {
        if config.provider == AiProviderKind::OpenAiCompatible
            && config
                .api_key
                .as_deref()
                .map(str::trim)
                .unwrap_or("")
                .is_empty()
        {
            return Err(AiError::MissingApiKey);
        }

        let http = Client::builder()
            .timeout(Duration::from_secs(60))
            .build()
            .map_err(|e| AiError::NetworkError {
                message: e.to_string(),
            })?;

        Ok(Self { config, http })
    }

    /// Asenkron sohbet tamamlama isteği gönderir (Swift tarafında `async throws -> String` olarak görünür).
    pub async fn complete(&self, messages: Vec<ChatMessage>) -> Result<String, AiError> {
        let base = self.config.base_url.trim_end_matches('/');
        let endpoint = if base.ends_with("/chat/completions") {
            base.to_string()
        } else if base.ends_with("/v1") {
            format!("{base}/chat/completions")
        } else {
            format!("{base}/v1/chat/completions")
        };

        let payload = OpenAiChatRequest {
            model: &self.config.model,
            messages: &messages,
            stream: false,
        };

        let mut req = self.http.post(&endpoint).json(&payload);
        if let Some(key) = &self.config.api_key {
            if !key.trim().is_empty() {
                req = req.bearer_auth(key.trim());
            }
        }

        let resp = req.send().await.map_err(|e| AiError::NetworkError {
            message: e.to_string(),
        })?;

        let status = resp.status();
        if !status.is_success() {
            let body = resp.text().await.unwrap_or_default();
            return Err(AiError::ApiError {
                status: status.as_u16(),
                body,
            });
        }

        let parsed: OpenAiChatResponse =
            resp.json().await.map_err(|e| AiError::InvalidResponse {
                message: e.to_string(),
            })?;

        parsed
            .choices
            .into_iter()
            .next()
            .map(|c| c.message.content)
            .ok_or_else(|| AiError::InvalidResponse {
                message: "Yanıt içinde `choices` alanı boş döndü".into(),
            })
    }
}
