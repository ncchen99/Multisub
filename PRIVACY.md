# MultiSub 隱私權政策

最後更新：2026 年 12 月 12 日

MultiSub 是 macOS 上的 Safari 延伸功能，在 Netflix 顯示雙語字幕與生字標註。這份文件說明 MultiSub 會處理哪些資料、資料會送到哪裡，以及你的選擇。

## 一句話版本

MultiSub 沒有帳號、沒有廣告，也沒有第三方分析追蹤。預設開啟的「MultiSub 免費內建 AI」僅會將你正在觀看影片的字幕文字與一組不可逆的裝置雜湊值送往 MultiSub API 伺服器（`multisub-api.ncchen99.workers.dev`）以進行即時翻譯與每日額度控管，不會要求登入，也不會收集你的個人身分資料。如果你希望完全離線，或直接連線至自己的 AI 服務，可隨時在 App 切換為「本機模型（MLX）」或自備 API Key（BYOK）。

## 會處理的資料

**Netflix 字幕文字。** 延伸功能讀取你正在看的影片字幕，用來顯示雙語字幕或標註生字。按「整理本集單字」時，會將該集的英文字幕交給 MultiSub App 整理成生詞本。

**免費內建 AI 的裝置雜湊值（Quota ID）。** 為了維持每日免費額度公平運作（每日 6 集影集或 3 部電影），MultiSub 會在本機以單向 SHA-256 雜湊演算法對 macOS 硬體識別碼（`IOPlatformUUID`）加上固定前綴後產生 64 字元的匿名雜湊值（無法回推原始硬體資訊或個人身分），用來向 `multisub-api.ncchen99.workers.dev` 註冊簽章憑證並計算每日額度。累計字幕句數與預估 API 費用統計僅儲存在你的 Mac 共享資料夾（`hosted-state.json`）供你在「關於與支持」頁面檢視。

**設定與快取。** 字幕模式、語言、字幕樣式、翻譯結果快取（包含影集和集數名稱）和生詞本，都存在你的 Mac 上（Safari 延伸功能的儲存空間與 App 共享資料夾）。按「整理本集單字」時，該集英文字幕會暫存在共享資料夾，整理完成後刪除；失敗時會暫留供重試，按「移除」或超過一天後刪除。

翻譯快取可在 App「一般設定 › 進階：快取與維護」刪除，生詞本可在「生詞本」刪除，本機模型與 API Key 可在「一般設定 › 進階：自備 API Key 或本機模型」移除。macOS 刪除 App 時不會自動清除共享資料夾與鑰匙圈項目，若想完全清除，請先在 App 內刪除這些資料再移除 App。

**自備 API Key（BYOK）。** 如果你在進階設定選擇自備雲端 AI，API Key 儲存在 macOS 鑰匙圈，只會附在送往你所選 AI 服務的請求裡。Netflix 網頁無法存取，也不會送到 MultiSub 開發者或 MultiSub API 伺服器。（自行從原始碼建置、且未附鑰匙圈權限的版本，會改存在僅 MultiSub 可讀的共享資料夾；Mac App Store 版本一律使用鑰匙圈。）

## 什麼時候會連上網路

| 情況 | 連到哪裡 | 送出的內容 |
|---|---|---|
| 「Netflix 雙語字幕」模式 | 只連到 Netflix，取得原文與官方第二語言字幕檔 | 不送出其他資料 |
| 使用預設「MultiSub 免費內建 AI」 | MultiSub API（`https://multisub-api.ncchen99.workers.dev`，由 Cloudflare Workers 託管，後端呼叫上游 AI 模型） | 單向雜湊後的匿名裝置 ID（註冊與額度控管）、影片 ID、分批字幕文字與目標語言（僅用於即時翻譯、詞彙表、生字標註與生詞本整理；不與任何帳號綁定） |
| 展開「可下載的模型」或下載本機 MLX 模型 | Hugging Face（`huggingface.co`） | 查詢模型檔案大小與下載權重，不含字幕。已下載的模型直接由本機載入，完全離線 |
| 使用自備 API Key（BYOK，你自己選的） | 你選擇的服務：Anthropic、OpenAI、OpenRouter、Google Gemini，或你自訂的網址 | 分批字幕文字、對應的官方字幕參考（若有）與目標語言，以及你的 API Key。直接從你的 Mac 送達該服務，不經過 MultiSub 伺服器 |
| 檢查更新（僅 GitHub 直接下載版） | GitHub Releases 公開 API | 一般的 HTTP 請求（Mac App Store 版本不含自我更新器） |

使用自備雲端 AI（BYOK）時，第一次針對某個服務按「儲存並測試」，App 會明確列出接收字幕的服務名稱（自訂網址會列出你填入的網址），經你同意後才會傳送字幕。未同意前不會送出任何字幕。這些服務的資料處理方式依其各自的隱私權政策：

- Anthropic：https://www.anthropic.com/legal/privacy
- OpenAI：https://openai.com/policies/privacy-policy
- OpenRouter：https://openrouter.ai/privacy
- Google：https://policies.google.com/privacy

若將 AI 引擎改為本機 MLX 模型，字幕處理全程在你的 Mac 離線完成，不會傳送任何字幕到網路。

## 不會做的事

- 不要求註冊帳號，不收集姓名、電子郵件或其他個人身分資訊
- 不使用廣告或第三方分析追蹤 SDK
- 不出售、分享或轉交你的資料給廣告商
- 不下載或儲存 Netflix 影片內容

## 兒童

MultiSub 不針對兒童設計，也不會刻意收集任何人的個人資料。

## 聯絡

有任何問題，請到 GitHub 開 issue：https://github.com/ncchen99/Multisub/issues

---

# MultiSub Privacy Policy

Last updated: December 12, 2026

MultiSub is a Safari extension for macOS that shows bilingual subtitles and word annotations on Netflix.

**In short:** MultiSub requires no account, contains no ads, and uses no third-party analytics SDKs. By default, MultiSub uses its **Built-in Free Hosted AI** (`https://multisub-api.ncchen99.workers.dev`), which sends only the subtitle lines being processed along with a one-way hardware-hashed anonymous device ID for daily quota enforcement. If you prefer fully offline processing or your own API provider, you can switch at any time to an on-device MLX model or your own BYOK cloud API key.

**Data processed on your Mac:** subtitles of the video you are watching, your preferences, subtitle styles, translation caches (with show/episode titles), vocabulary lists, and local cumulative hosted AI usage stats (`hosted-state.json`). When you click "Organize this episode's words" (整理本集單字), the episode's English subtitles are staged in the shared App Group container until extraction completes (or kept briefly for Retry on failure). You can clear caches under General Settings → Advanced: Cache & Maintenance, delete word lists in Vocabulary, and remove models or API keys under General Settings → Advanced: BYOK or Local Models.

**Built-in Free Hosted AI & Quota ID:** To enforce the fair daily free quota (6 episodes or 3 movies per day), MultiSub derives a one-way SHA-256 hash from your Mac's hardware `IOPlatformUUID` with a fixed prefix (an irreversible 64-character hex string that cannot identify you personally) and sends it to `https://multisub-api.ncchen99.workers.dev` to issue a signed bearer token and track daily quota usage.

**BYOK API keys** are entered in the MultiSub app and stored in the macOS Keychain (Mac App Store builds always use the Keychain). Keys are sent only directly from your Mac to the AI provider you selected — never to Netflix and never to MultiSub's servers. Before sending subtitles to any BYOK provider (or custom URL), the app asks for your explicit consent naming that recipient.

**Network connections:**

- **"Netflix bilingual subtitles" mode** connects only to Netflix to fetch official subtitle tracks.
- **Built-in Free Hosted AI (default)** connects to `https://multisub-api.ncchen99.workers.dev` (Cloudflare Workers proxying upstream LLM inference) with the anonymous device hash, movie ID, subtitle batches, and target language.
- **On-device MLX models** contact Hugging Face (`huggingface.co`) only when checking model sizes or downloading weights (no subtitle text). Once downloaded, inference runs 100% locally offline.
- **Optional BYOK cloud providers** (Anthropic, OpenAI, OpenRouter, Google Gemini, or a custom URL) receive subtitle batches directly from your Mac under their respective privacy policies.
- **Update checks** (GitHub direct-download builds only) query the public GitHub Releases API. Mac App Store builds contain no self-updater.

**We don't** require accounts; collect personal identity data, crash reports, or tracking analytics; use ad SDKs; sell user data; or download/store Netflix video.

**Contact:** https://github.com/ncchen99/Multisub/issues
