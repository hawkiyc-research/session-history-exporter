# 對話紀錄匯出工具 · Session History Exporter

[中文說明](#中文說明) · [English](#english)

<p>
  <img src="docs/images/icon-graphite.png" width="96" alt="石墨匯出 / Graphite Export">
  <img src="docs/images/icon-document.png" width="96" alt="對話成文件 / Chat to Document">
  <img src="docs/images/icon-timeline.png" width="96" alt="時間軸選取 / Timeline Select">
  <img src="docs/images/icon-layers.png" width="96" alt="黑白疊層 / Mono Layers">
</p>

## 中文說明

這是一個在 macOS 上執行的本機工具。它可以把 **ChatGPT（Codex）**、**Claude（Claude Code）** 和 **Google Antigravity** 存在電腦裡的對話紀錄，匯出成 Markdown、JSON、CSV 或純文字檔。

- 全程離線，不需要登入任何帳號。
- 原始資料不會被修改。

### 功能

- **三種來源：** 一個視窗就能瀏覽三個工具的本機對話。
- **依專案找對話。** 中欄按專案分組，展開後顯示來源 app 的對話名稱。沒有專案的對話歸在 `headless`。
- **批次匯出。** 可勾選同一個 app 中的多段對話、多個專案或整個 app，合併成一個檔案。
- **單段逐則勾選。** 以「問題」和「回答」為單位列出整段對話。
  - 快選按鈕：全部、只選問題、只選回答、全不選、反選。
  - 按住 Shift 再按勾選框，可以一次勾選或取消一段範圍。
  - 點一下某一列，可以先展開完整內容確認。
- **單段的內容選項。** 除了文字問答，也可以分別開關以下內容。
  - 推理過程
  - 工具呼叫與指令輸出
  - 檔案修改內容（diff）
  - 子代理對話
  - 系統訊息與錯誤
- **單段的長度上限。** 可以設定每一項工具輸出最多保留幾個字元，避免匯出檔過大。
- **四種輸出格式：** Markdown、JSON、CSV、Text。
- **四款 app 圖示：** 可以在設定裡切換。
- **介面語言：** 繁體中文、英文、西班牙文、德文、法文、日文、韓文，或跟隨系統。匯出檔裡由 app 產生的標籤（例如「問題」「回答」、對話資訊表）也使用同一種語言。

### 支援的資料來源

| 來源 | 讀取的位置 | 清單上顯示的名稱 |
|---|---|---|
| ChatGPT（Codex） | `~/.codex` 裡的 `state_*.sqlite`、`thread_history_*.sqlite`、`session_index.jsonl`，以及 `.codex-global-state.sqlite` 裡的專案、對話歸屬與無專案清單 | ChatGPT 桌面 app 的 Codex 側邊欄名稱 |
| Claude（Claude Code） | `~/.claude/projects`、`~/.config/claude/projects` 裡的對話紀錄（`.jsonl`）；Claude 桌面版的對話資訊在 `~/Library/Application Support/Claude/claude-code-sessions` | 依序採用：Claude 桌面版側邊欄的標題、Claude Code 的自訂標題、第一則訊息 |
| Antigravity | `~/.gemini` 底下 `antigravity`、`antigravity-ide`、`antigravity-cli` 三個資料夾裡的 `conversation_summaries.db` 和 `conversations/*.db`；只有舊格式（`.pb`）的對話，改讀 `brain` 資料夾裡的純文字紀錄 | Antigravity 側邊欄的標題 |

**不支援的對話：** 這個工具只讀取上述 app 存在本機的對話。下面兩種對話存放在伺服器上，不在本機，所以讀不到：
- 網頁版或桌面 app 裡的一般 ChatGPT 聊天。
- Claude.ai 的一般聊天。

### 舊版 app 的對話

這三個工具都改過存放對話的位置或格式。下表是較早版本留下的對話能匯出到什麼程度：

| 來源 | 可以匯出 | 無法匯出 |
|---|---|---|
| ChatGPT（Codex） | 問題、回答、檔案修改、網路搜尋、MCP 工具呼叫 | 執行的指令和指令輸出；推理過程也可能不完整 |
| Claude（Claude Code） | 全部內容，包括子代理對話 | 已經被 Claude Code 刪除的對話（預設只保留 30 天） |
| Antigravity | 資料庫格式（`.db`）的對話；舊格式（`.pb`）的對話，需要本機還留有它的純文字紀錄 | 沒有純文字紀錄的 `.pb` 對話，清單上會列出，但讀不到內容 |

**Codex 的指令為什麼會缺：**
- 早期版本的 Codex 把對話存成 `~/.codex/sessions` 底下的檔案。更新之後，Codex 會把舊對話轉進資料庫，但沒有轉入執行過的指令。
- 這個工具只讀資料庫，所以匯出檔裡不會有那些指令。實際測試中，大約從 Codex 0.149（2026 年 8 月）開始，多數對話才有指令紀錄。
- 原始檔案仍然留在 `~/.codex/sessions`，需要時可以自行查看。
- 如果 app 顯示 Codex 的版本可能太舊，請更新 ChatGPT / Codex 並開啟一次，再按「重新整理」。

### 系統需求

- macOS 14 Sonoma 或更新版本。
- 用 Homebrew 安裝，或直接下載 ZIP：需要 Apple 晶片（M 系列）的 Mac。
- 從原始碼建置：需要 Xcode 16 或更新版本，或者含 Swift 6 的 Command Line Tools。Intel Mac 沒有測試過。

### 用 Homebrew 安裝（建議）

先安裝 [Homebrew](https://brew.sh/)，再執行：

```bash
brew install --cask hawkiyc-research/tap/session-history-exporter
```

裝好之後，第一次開啟需要手動允許，做法請看「[第一次開啟](#第一次開啟)」。

**更新：**

```bash
brew update
```

```bash
brew upgrade --cask hawkiyc-research/tap/session-history-exporter
```

**移除：**

```bash
brew uninstall --cask hawkiyc-research/tap/session-history-exporter
```

- 移除時會保留 app 的偏好設定。加上 `--zap` 會一併清除。對話紀錄和匯出檔都不受影響。
- 如果「應用程式」資料夾裡已經有自己建置的同版本 app，安裝指令加上 `--adopt`，就能交給 Homebrew 管理。
- 版本與指令也可以在[套件頁面](https://hawkiyc-research.github.io/homebrew-tap/cask/session-history-exporter/)查看。
- 不使用 Homebrew 時，可以到 [GitHub Releases](https://github.com/hawkiyc-research/session-history-exporter/releases) 下載 ZIP，解壓縮後把 app 拖進「應用程式」資料夾。

### 從原始碼建置

```bash
git clone https://github.com/hawkiyc-research/session-history-exporter.git
cd session-history-exporter
scripts/build_app.sh --install
```

這個指令會做三件事：
1. 編譯程式。
2. 組成 `SessionHistoryExporter.app`，並做本機簽章。
3. 複製到「應用程式」資料夾（`/Applications`）。完成後就能在 Launchpad 或 Spotlight 找到它。

**其他用法：**
- 只建置、不安裝：執行 `scripts/build_app.sh`，成品放在系統暫存資料夾，最後一行會顯示完整位置。這一份是給 `scripts/package_release.sh` 打包用的，打包後會自動刪除；只建置不打包時，用完請自行刪除。macOS 會登記它在各處找到的 app，暫存資料夾也包括在內，app 更新工具看到同一個 app 有兩份時會停止更新。
- 加上 `--install` 時，安裝完成後暫存的那一份會自動刪除，電腦上只留「應用程式」裡那一份。
- 安裝到其他資料夾：`INSTALL_DIR=~/Applications scripts/build_app.sh --install`
- 更新到新版本：先 `git pull`，再執行一次 `scripts/build_app.sh --install`。
- 已經用 Homebrew 安裝時，`--install` 會停下來，因為自行建置的版本會蓋掉 Homebrew 管理的那一份，macOS 對它的允許也會失效。請先 `brew uninstall --cask session-history-exporter`；確定要直接覆蓋時，改用 `ALLOW_HOMEBREW_OVERWRITE=1 scripts/build_app.sh --install`。
- 建置結束時，腳本會檢查 macOS 是否還登記了其他位置的同一個 app（例如舊版建置留下的），有的話會列出位置並以錯誤結束。刪掉那些副本後再執行一次即可。

### 第一次開啟

這個 app 沒有經過 Apple 公證。用 Homebrew 或 ZIP 安裝時，macOS 會阻擋第一次開啟：
1. 開啟 app，出現警告後先關閉警告。
2. 到「系統設定 → 隱私權與安全性」，找到 SessionHistoryExporter，按「強制打開」。
3. 之後就能正常開啟。

**更新之後：** 從 0.1.1 起，每個版本都用同一張憑證簽章。用 Homebrew 更新時會沿用你先前的允許，不需要再按一次「強制打開」。有兩種情況例外：
- 從 0.1.0 更新時，因為簽章方式不同，需要再允許一次。
- 自己下載 ZIP 更新時，macOS 可能會再詢問一次。

如果 macOS 顯示的是惡意軟體或檔案損毀警告，請不要繼續開啟。

自己在本機從原始碼建置的 app，不會出現這個警告。

**權限：** 這個工具讀取的都是家目錄下的一般資料夾。目前測試時，不需要另外授予「完整磁碟取用權限」。如果 macOS 跳出存取詢問，選「允許」即可。

### 使用方式

1. **左欄選一個來源。** 點 app 名稱可瀏覽，勾選名稱前的方框可全選。右邊數字是依封存設定可選取的對話總數。切換 app 會清除上一個來源的勾選。
   - 在「設定⋯」（⌘,）的「語言」下方，可切換「對話」裡的「顯示已封存的對話」。預設開啟，重新開啟 app 時會保留上次的選擇。
   - **開啟時，勾選整個 app 或專案會包含已封存的對話。關閉時，清單和匯出都會排除已封存的對話。** 已勾選的整個 app 或專案也會隨設定調整。正在進行的匯出會沿用開始時的選取範圍。
2. **中欄找專案。** 點專案名稱可展開或收合。第一次開啟時全部收合，之後各 app 會分別記住展開的專案，包含 `headless`。
   - **`headless` 固定排在最後。** 其餘專案依組內最新訊息由新到舊排列。所有群組（包含 `headless`）內的對話都依最後一則使用者訊息或助理回覆的時間由新到舊排列。隱藏封存對話後會重新計算排序。若本機紀錄缺少訊息時間，會依序採用最後活動時間、建立時間。
   - 有專案指派時優先採用來源提供的名稱，其餘依工作目錄分組。同名的不同目錄分開顯示，將指標停在專案名稱上可查看路徑。無工作目錄及可辨識的 Claude、Codex 自動暫存目錄歸入 `headless`。
   - 搜尋對話名稱、專案或路徑會暫時展開符合的群組。清除搜尋就會恢復原來的收合狀態。
3. **勾選匯出範圍。** 點對話名稱只開啟該段，使用前方的方框可複選。勾選專案會選取該組的所有對話。上層方框的橫線代表只選取部分對話。
   - 搜尋只影響畫面。勾選整個 app 或專案時也會選取搜尋隱藏且符合封存設定的對話。收合群組不會取消勾選。
   - **只選一段**時，右欄可逐則勾選問題和回答，並用「內容選項」選擇附加內容及工具輸出長度上限。
     - 問題顯示提問時間，回答顯示最後一段回覆正文的時間。展開後可查看各段內容自己的時間。無論欄寬，時間戳都以本機時區顯示完整日期與時分，例如 `2026-08-09 16:43`。將指標停在時間上可查看時區。沒有時間資料時顯示「—」。
     - 「設定⋯」→「對話」裡的「顯示訊息時間戳」預設開啟。工具會記住這項顯示設定，切換時不影響勾選或匯出內容。
     - 展開問題或回答後，往下捲動時，該筆的標題列會固定在快速選取按鈕下方，直到內容捲完。可直接勾選或按住 Shift 連續勾選。點標題或右側箭頭只會收合這一筆，保留其他問答的展開與勾選狀態。
     - 從固定標題列收合後，該筆摘要會留在閱讀區頂端。若後面的問答不足一頁，清單會靠底對齊。
     - 對話超過一頁時，按右欄上方中央的 ↑ 可回到開頭，按下方中央的 ↓ 可跳到結尾。到達頂端或底端時，該方向的按鈕會隱藏。
   - **選取兩段以上**時，右欄列出即將匯出的對話。每段會包含本機可讀取的全部問答和附加內容，不限長度。取消勾選至只剩一段，原有的內容選項就會恢復。
4. **選擇格式並按「匯出…」**（⌘E），選擇存檔位置。批次匯出依右欄順序寫入同一個檔案，可在完成前取消。完成後按「在 Finder 中顯示」即可找到檔案。

#### 重新整理

啟動工具或切換左欄來源時，只更新該來源的專案與對話清單。即使先前瀏覽過這個來源，也會重新檢查。點開一段對話時才讀取全文。

從其他 app 切換回來、按「重新整理」或使用 ⌘R，都會更新目前來源的清單，並保留仍存在的勾選項目。

- **已開啟一段對話**時，會再讀取該段的完整內容，即使名稱和時間沒有變動。仍可看到原來的內容，更新完成後即可匯出。
- **未開啟對話或已勾選多段**時，只更新清單。批次匯出會在確認存檔位置後讀取勾選的對話。若重新整理後只剩一段勾選，點開該段即可挑選問答。

**手動勾選的問答會依 ID 保留。** 即使倒回後內容或順序改變，只要 ID 相同，就會勾選並匯出最新內容。已消失的 ID 會取消勾選，取代它的新 ID 也不會自動勾選。Shift 範圍選取和「反選」同樣適用。

若只在對話末尾新增問答，預設全選及「全部」「只選問題」「只選回答」會自動勾選符合條件的新項目。手動調整勾選後，新增的問答要自行勾選。

若更新失敗，請按「重新整理」重試。app 會記住來源、專案展開狀態、格式和單段的內容選項。重新開啟時，匯出勾選會清空。

#### 預設檔名

檔名依實際勾選的對話決定。時間採用本地時區的 `YYYYMMDDHHMMSS`。來源名稱使用 `ChatGPT`、`Claude` 或 `Antigravity`。

| 選取範圍 | 檔名範例 |
|---|---|
| 單段對話 | `桌布截斷問題_20261223154000.md` |
| 同一專案的多段對話 | `Claude_session_history_tool_20261223154000.json` |
| 多段都在 `headless` | `ChatGPT_headless_20261223154000.csv` |
| 同一 app 跨專案 | `Antigravity_20261223154000.txt` |

### 匯出格式

單段保留原有格式。多段的 Markdown 和 Text 會逐段列出標題與資訊，JSON 最外層為對話物件陣列，CSV 共用一列欄名，並加上 `source`、`project`、`session_id`、`session_title`、`workspace`、`warnings` 六欄。若來源有讀取提示，批次匯出檔會在對應的對話中標示。

| 格式 | 內容 |
|---|---|
| Markdown | 開頭是對話資訊表，接著依序排列「問題 N」「回答 N」。指令放在程式碼區塊，檔案修改放在 diff 區塊，推理用引言格式，工具輸出放在可以展開收合的區塊裡。 |
| JSON | 三種來源共用同一套結構（`format_version` 為 1）。每個對話物件包含對話資訊與 `blocks`。每個問題或回答的 `entries` 列出各筆內容，欄位有 `role`、`category`、`title`、`text`、`output`、`attributes`。子代理對話放在 `children`。 |
| CSV | 一列一筆內容，存成帶 BOM 的 UTF-8，用 Excel 或 Numbers 開啟時中文不會亂碼。子代理的內容也各自一列，用 `depth`（層級）和 `parent`（所屬項目）標示從屬關係。 |
| Text | 純文字，子代理對話用縮排表示。 |

### 介面語言

1. 開啟「設定⋯」（快捷鍵 ⌘,），在「語言」區塊的「介面語言」選擇「跟隨系統」「繁體中文」「English」「Español」「Deutsch」「Français」「日本語」或「한국어」。
2. app 裡的文字和匯出檔裡的標籤會立即切換。選單列、視窗標題等由 macOS 提供的文字，會在重新開啟 app 後切換。
3. 「跟隨系統」會依照 macOS「系統設定 → 一般 → 語言與地區」裡的偏好語言順序，選第一個支援的語言；都不支援時使用英文。

對話內容本身不會被翻譯，只有 app 產生的文字會切換。

### App 圖示

| 石墨匯出（預設） | 對話成文件 | 時間軸選取 | 黑白疊層 |
|:---:|:---:|:---:|:---:|
| <img src="docs/images/icon-graphite.png" width="80" alt="石墨匯出"> | <img src="docs/images/icon-document.png" width="80" alt="對話成文件"> | <img src="docs/images/icon-timeline.png" width="80" alt="時間軸選取"> | <img src="docs/images/icon-layers.png" width="80" alt="黑白疊層"> |

**怎麼換圖示：**
1. 點選單列上的 app 名稱選單（SessionHistoryExporter），選「設定⋯」（快捷鍵 ⌘,）。
2. 點選喜歡的圖示。Dock 上的圖示會立刻更換。
3. Finder 和 Launchpad 會稍晚才更新。Launchpad 有快取，如果一直沒有更新，重新登入即可。
4. 想還原時，選回「石墨匯出」。

**技術說明：**
- 自訂圖示存放在 app 本身。
- 換成非預設圖示後，用 `codesign --verify` 檢查 app 會回報內容有變動。這不影響 app 執行。
- 重新建置時，打包腳本會自動處理這個狀況。app 下次啟動時，會自動重新套用你選的圖示。

### 隱私與安全

- 程式裡沒有任何網路功能，不會把資料傳到任何地方。
- 只讀取上面表格列出的對話資料，不會讀取登入憑證。例如下面這些檔案都不會讀：
  - `~/.codex/auth.json`
  - `~/.claude/.credentials.json`
  - `~/.gemini` 裡的 OAuth token 檔
- 讀取資料庫的方式：
  - 先在暫存資料夾複製一份快照。這種複製利用 APFS 的機制，幾乎不佔空間。
  - 讀完就刪除快照。
  - 原始資料不會被修改，也不會和正在執行的 app 搶同一個檔案。
- 匯出檔只會寫到你自己選的位置。
- 批次匯出包含完整的工具輸出和檔案修改，可能含有對話中出現的機密資料。分享檔案前請先檢查內容。

### 進階設定（環境變數）

| 變數 | 用途 | 預設值 |
|---|---|---|
| `CODEX_HOME` | Codex 資料夾 | `~/.codex` |
| `CODEX_SQLITE_HOME` | Codex 資料庫所在的資料夾 | 和 `CODEX_HOME` 相同 |
| `CLAUDE_CONFIG_DIR` | Claude Code 設定資料夾。設定後只讀這一個資料夾 | `~/.claude` 和 `~/.config/claude` |
| `ANTIGRAVITY_HOME` | Antigravity 資料夾。設定後只讀這一個資料夾 | `~/.gemini` 底下的 `antigravity`、`antigravity-ide` 和 `antigravity-cli` |
| `SESSION_EXPORTER_WORKERS` | 同時讀取的工作數上限。批次匯出另依可用記憶體調整，同時最多處理 3 段對話 | CPU 核心數減去保留核心數，最少 1 |
| `SESSION_EXPORTER_RESERVED_CORES` | 保留給其他程式使用的核心數 | `6` |

從 Finder 或 Launchpad 開啟的 app，讀不到終端機裡設定的環境變數。需要這些設定時，請從終端機直接執行 app 裡的程式，例如：

```bash
CODEX_HOME=/path/to/codex /Applications/SessionHistoryExporter.app/Contents/MacOS/SessionHistoryExporter
```

### 已知限制

- **資料格式可能改變：** 三家工具都沒有公開本機資料的格式，app 更新後格式可能會變。
  - 如果遇到格式對不上的情況，這個工具會停止讀取，並顯示「資料格式與目前支援的版本不同」，不會輸出可能有錯的內容。
- **舊版 app 的對話：** 有些內容無法匯出，請看「[舊版 app 的對話](#舊版-app-的對話)」。
- **Codex 子代理：** Codex 的資料庫裡沒有每一個子代理的對話。資料庫裡沒有的子代理，匯出檔只會列出名稱並註明這一點。
- **Codex 分支對話：** 從另一段對話分支出來的對話，只會匯出分支之後的內容。分支之前的內容，請從原本的對話匯出。
- **Claude 的 Workflow 工具：** 由它啟動的代理，對話內容不會匯出。
- **Antigravity：** 它的資料格式是從本機資料推斷出來的，是三個來源裡最可能因為 app 更新而失效的。
- **圖片：** 不會嵌入匯出檔，只會標示「[圖片]」。
- 每次匯出限同一個來源，可跨專案。
- **介面語言：** 沒有簡體中文，也沒有上述七種以外的語言。偏好語言都不支援時，「跟隨系統」會顯示英文。
- **公證：** 沒有經過 Apple 公證，第一次開啟需要手動允許，請看「[第一次開啟](#第一次開啟)」。

### 開發

```text
Sources/SessionHistoryCore       讀取來源、資料模型、匯出（沒有介面，可以單獨測試）
Sources/SessionHistoryUI         SwiftUI 介面、圖示繪製與切換
Sources/SessionHistoryExporter   App 進入點
Tests/SessionHistoryCoreTests    單元測試（Swift Testing）
Tests/SessionHistoryUITests      專案收合、選取、重新整理與匯出流程測試
scripts/build_app.sh             建置 .app；加上 --install 會安裝到 /Applications
scripts/app_copies.sh            建置與打包腳本共用：刪除暫存的 app、檢查其他登記的副本
scripts/package_release.sh       把建置好的 .app 簽章並打包成發布用的 ZIP，顯示 SHA-256
scripts/release_signing.py       建立發布用的簽章憑證，並用它簽署發布版本
scripts/registered_copies.swift  列出 macOS 登記的其他 app 副本；建置與打包腳本會自動執行
scripts/render_icons.sh          重新產生 packaging/AppIcon.icns 和 docs/images 裡的圖示預覽
packaging/                       Info.plist、內建圖示、各語言的 app 名稱（*.lproj）、簽章憑證的公開指紋
```

常用指令：

```bash
swift build
```

```bash
swift test
```

```bash
open Package.swift
```

- `open Package.swift` 會用 Xcode 開啟整個專案，可以使用 SwiftUI 預覽。
- 執行 `SESSION_EXPORTER_STRESS_TEST=1 swift test --filter BatchExporterTests` 可用 51 段模擬對話測試批次匯出。測試會建立約 420 MiB 的暫存 JSON 檔，並列出起始並行數上限、匯出大小和測試程序的記憶體峰值。
- **新增資料來源：** 實作 `SessionSource` 協定（`listSessions()` 和 `loadTranscript(for:)`），再加進 `AppModel.defaultSources()`。
- **修改圖示：** 改完 `Sources/SessionHistoryUI/Icons/AppIconArtwork.swift` 之後，執行 `scripts/render_icons.sh`，更新內建圖示和預覽圖。
- **介面文字：** 每一段文字都用 `tr("中文", "English")` 把中文和英文寫在一起（定義在 `Sources/SessionHistoryCore/Support/Localization.swift`）。西班牙文、德文、法文、日文、韓文放在同一個目錄的 `Translations.swift`，以英文原文查找，插入的數值寫成 `{1}`、`{2}`。新增或修改文字時，七種語言要一起改；漏掉的話測試會失敗。
- **發布新版本：**
  1. 修改 `packaging/Info.plist` 的 `CFBundleShortVersionString` 和 `CFBundleVersion`。
  2. 依序執行 `scripts/build_app.sh` 和 `scripts/package_release.sh`。
  3. 建立 `vX.Y.Z` 標籤，並在 GitHub Release 附上 `SessionHistoryExporter-X.Y.Z.zip`。
  4. 正式版發布後，`.github/workflows` 裡的流程會通知 [homebrew-tap](https://github.com/hawkiyc-research/homebrew-tap) 核對並更新版本。倉庫變數 `TAP_APP_CLIENT_ID` 沒有設定時，會略過通知。
- **發布用的簽章憑證：**
  - 所有發布版本都必須用同一張自簽憑證，使用者更新後才不用重新允許。`scripts/package_release.sh` 找不到這張憑證時會停止，不會改用其他簽章。
  - 私鑰加密存放在 `~/.release-signing/SessionHistoryExporter.p12`（唯讀並鎖定，避免誤刪），密碼在登入鑰匙圈。Git 裡只有公開指紋 `packaging/ReleaseSigner.sha256`。
  - 請備份私鑰檔和密碼。遺失後無法重建，換新憑證會讓所有使用者再允許一次。
  - 自行 fork 並發布時，請先刪除 `packaging/ReleaseSigner.sha256`，再執行一次 `scripts/release_signing.py init` 建立自己的憑證。

### 授權

本專案採用 MIT 授權條款，詳見 [LICENSE](LICENSE)。

ChatGPT、Codex、Claude、Claude Code、Antigravity 是各自公司的商標。這個工具是獨立開發的，和這些公司沒有關聯。

---

## English

Session History Exporter is a local macOS app. It exports conversation history that **ChatGPT (Codex)**, **Claude (Claude Code)** and **Google Antigravity** keep on your Mac, as Markdown, JSON, CSV or plain text.

- It works offline and needs no account sign-in.
- It never modifies the original data.

### Features

- **Three sources:** browse the local conversations of all three tools in one window.
- **Browse by project.** Expand a project in the middle column to see conversation names from the source app. Conversations without a project appear under `headless`.
- **Export conversations together.** Select several conversations, several projects or an entire app and save them in one file.
- **Choose individual messages in one conversation.** Each question and answer has its own checkbox.
  - Quick buttons: All, Questions Only, Answers Only, None, Invert.
  - Shift-click a checkbox to check or uncheck a whole range at once.
  - Click a row to expand its full content before exporting.
- **Choose details for a single conversation.** Along with the question and answer text, you can include any of the following.
  - Reasoning
  - Tool calls and command output
  - File changes (diffs)
  - Sub-agent conversations
  - System messages and errors
- **Limit tool output for a single conversation.** Set the maximum number of characters to keep for each tool result.
- **Four export formats:** Markdown, JSON, CSV, Text.
- **Four app icons:** switch between them in Settings.
- **Interface language:** English, Traditional Chinese, Spanish, German, French, Japanese, Korean, or follow the system. Labels that the app writes into exports (Question, Answer, the conversation info table) use the same language.

### Supported sources

| Source | Where it reads | Name shown in the list |
|---|---|---|
| ChatGPT (Codex) | `state_*.sqlite`, `thread_history_*.sqlite` and `session_index.jsonl` in `~/.codex`, plus projects, assignments and the list of conversations without projects in `.codex-global-state.sqlite` | The Codex sidebar name in the ChatGPT desktop app |
| Claude (Claude Code) | Transcripts (`.jsonl`) in `~/.claude/projects` and `~/.config/claude/projects`; Claude desktop app session info in `~/Library/Application Support/Claude/claude-code-sessions` | In order: the Claude desktop sidebar title, the Claude Code custom title, the first message |
| Antigravity | `conversation_summaries.db` and `conversations/*.db` in the `antigravity`, `antigravity-ide` and `antigravity-cli` folders of `~/.gemini`; for conversations that exist only in the old `.pb` format, the plain-text log in the `brain` folder | The Antigravity sidebar title |

**Unsupported conversations:** the tool only reads conversations these apps store on your Mac. These two kinds are kept on the providers' servers, not on your Mac, so they cannot be read:
- Regular ChatGPT chats, on the web or in the desktop app.
- Regular Claude.ai chats.

### Conversations from older app versions

All three tools have changed where or how they store conversations. This is what can be exported from conversations that earlier versions left behind:

| Source | Exported | Not exported |
|---|---|---|
| ChatGPT (Codex) | Questions, answers, file changes, web searches, MCP tool calls | Commands that were run and their output; reasoning may also be incomplete |
| Claude (Claude Code) | Everything, including sub-agent conversations | Conversations that Claude Code has deleted (it keeps 30 days by default) |
| Antigravity | Conversations in the database format (`.db`); those in the old `.pb` format if their plain-text log is still on your Mac | `.pb` conversations without a plain-text log: they are listed, but their content cannot be read |

**Why Codex commands are missing:**
- Early Codex versions stored conversations as files in `~/.codex/sessions`. After an update, Codex converts old conversations into its database, but not the commands that were run.
- This tool reads only the database, so those commands are not in the export. In testing, most conversations had command records only from about Codex 0.149 (August 2026) on.
- The original files are still in `~/.codex/sessions` if you need them.
- If the app says your Codex version may be too old, update ChatGPT / Codex, open it once, and click Refresh.

### Requirements

- macOS 14 Sonoma or later.
- To install with Homebrew or from the ZIP: a Mac with Apple silicon (M series).
- To build from source: Xcode 16 or later, or the Command Line Tools with Swift 6. Intel Macs are untested.

### Install with Homebrew (recommended)

Install [Homebrew](https://brew.sh/) first, then run:

```bash
brew install --cask hawkiyc-research/tap/session-history-exporter
```

The first launch has to be allowed by hand; see [First launch](#first-launch).

**Update:**

```bash
brew update
```

```bash
brew upgrade --cask hawkiyc-research/tap/session-history-exporter
```

**Uninstall:**

```bash
brew uninstall --cask hawkiyc-research/tap/session-history-exporter
```

- Uninstalling keeps the app's preferences. Add `--zap` to remove them too. Your conversations and exported files are never touched.
- If `/Applications` already holds a copy of the same version that you built yourself, add `--adopt` to the install command to let Homebrew manage it.
- The [package page](https://hawkiyc-research.github.io/homebrew-tap/en/cask/session-history-exporter/) also lists the version and the commands.
- Without Homebrew, download the ZIP from [GitHub Releases](https://github.com/hawkiyc-research/session-history-exporter/releases), unzip it and drag the app to the Applications folder.

### Build from source

```bash
git clone https://github.com/hawkiyc-research/session-history-exporter.git
cd session-history-exporter
scripts/build_app.sh --install
```

This command does three things:
1. Compiles the code.
2. Assembles `SessionHistoryExporter.app` and signs it ad hoc.
3. Copies it to `/Applications`. After that, you can find it in Launchpad or Spotlight.

**Other options:**
- Build without installing: run `scripts/build_app.sh`. The app goes to a temporary folder; the last line shows where. That copy is meant for `scripts/package_release.sh`, which deletes it after packing; if you only build, delete it when you are done. macOS registers apps it finds almost anywhere, the temporary folder included, and app updaters stop when they see two copies of the same app.
- With `--install`, the temporary copy is deleted once the app is installed, so only the copy in Applications remains.
- Install to another folder: `INSTALL_DIR=~/Applications scripts/build_app.sh --install`
- Update to a new version: run `git pull`, then `scripts/build_app.sh --install` again.
- If you installed the app with Homebrew, `--install` stops: your own build would replace the copy Homebrew manages, and the approval macOS keeps for it would no longer apply. Run `brew uninstall --cask session-history-exporter` first, or `ALLOW_HOMEBREW_OVERWRITE=1 scripts/build_app.sh --install` to replace it anyway.
- At the end of a build the script checks whether macOS has other copies of the app registered (left over from older builds, for example). If so, it lists them and exits with an error. Remove those copies and run it again.

### First launch

The app is not notarized by Apple. When it was installed with Homebrew or from the ZIP, macOS blocks the first launch:
1. Open the app and close the warning that appears.
2. In System Settings → Privacy & Security, find SessionHistoryExporter and click "Open Anyway".
3. From then on it opens normally.

**After an update:** from 0.1.1 on, every version is signed with the same certificate. Updates through Homebrew keep your earlier approval, so you do not have to click "Open Anyway" again. There are two exceptions:
- Updating from 0.1.0 needs one more approval, because that version was signed differently.
- When you update with a ZIP you downloaded yourself, macOS may ask again.

If macOS warns about malware or a damaged file instead, do not open the app.

An app you build from source on your own Mac opens without this warning.

**Permissions:** the tool only reads ordinary folders in your home directory. In testing it needed no Full Disk Access. If macOS asks for access, click Allow.

### Usage

The labels below are those of the English interface (see [Interface language](#interface-language)).

1. **Pick one source in the left column.** Click the app name to browse or check the box beside it to select all conversations allowed by the archive setting. The number shows how many you can select. Switching sources clears the previous selection.
   - Open Settings… (⌘,) and look under Conversations, just below Language. **Show archived conversations** is on by default. The app remembers your choice across launches.
   - **When on, selecting an entire app or project includes archived conversations. When off, the list and exports exclude them.** Changing the setting also updates whole apps and projects already selected. An export in progress keeps the selection it started with.
2. **Find a project in the middle column.** Click a project name to expand or collapse it. All projects start collapsed. The app then remembers which projects you expanded for each source, including `headless`.
   - **The `headless` group always appears last.** Other projects appear in order of their latest message, newest first. Within every group, including `headless`, conversations appear newest first by the time of the last user message or assistant reply. Hiding archived conversations removes them from this calculation. If message timestamps are unavailable, the app uses the last activity time, then the creation time.
   - The app uses project assignments and names from the source when available. Otherwise, it groups conversations by working directory. Folders with the same name stay separate. Hover over a name to see its path. Conversations with no working directory or a recognized temporary Claude or Codex workspace appear under `headless`.
   - Searching by conversation name, project or path temporarily expands matching groups. Clear the search to restore the previous view.
3. **Choose what to export.** Click a conversation name to open it on its own. Use the checkboxes to select several conversations or whole projects. A dash in a checkbox indicates a partial selection.
   - Searching only changes the view. Selecting an app or project also includes conversations hidden by search if the archive setting allows them. Collapsing a group preserves your selection.
   - **With one conversation selected**, check individual questions and answers on the right. Use Content to choose details and limit tool output.
     - Questions show when they were asked. Answers show the time of the last part of the reply. Expand a row to see each entry’s own time. Timestamps show the full local date and time to the minute at any column width, for example `2026-08-09 16:43`. Hover over a timestamp to see the time zone. A dash (—) indicates an unavailable time.
     - **Show message timestamps** in Settings… → Conversations is on by default. The app remembers this display preference. Changing it preserves your selection and has no effect on exported files.
     - As you scroll through an expanded question or answer, its header stays below the quick selection buttons until you reach the end of that message. Click its checkbox or Shift-click to select a range. Click the header or its arrow to collapse just that message. Other rows stay open and all checkmarks are preserved.
     - When you collapse a pinned message, its summary stays at the top of the reading area. If less than a page remains, the list aligns to the bottom.
     - When the conversation spans more than one page, click ↑ at the top center of the message list to jump to the beginning or ↓ at the bottom center to jump to the end. Each button disappears when you reach its end of the list.
   - **With two or more conversations selected**, the right column lists the conversations to export. Each includes all locally available questions, answers and details with no length cap. Returning to one conversation restores your content options.
4. **Choose a format and click Export…** (⌘E), then choose where to save. A batch goes into one file in the order shown on the right. You can cancel before it finishes. Click Show in Finder to reveal the saved file.

#### Refreshing conversations

On launch or when you switch sources in the sidebar, the app updates only that source’s projects and conversation list, even if you visited it earlier. Opening a conversation loads its full contents.

Returning from another app, clicking Refresh and pressing ⌘R all update the current source’s list and keep checks for items that still exist.

- **With one conversation open**, the app also reloads its full contents, even if its title and timestamp are unchanged. The previous contents remain visible until the update finishes and export becomes available.
- **With no conversation open or multiple conversations checked**, only the list is refreshed. A batch export reads the checked conversations after you confirm the save location. If a refresh leaves only one conversation checked, open it to choose individual messages.

**Manual selections follow question and answer IDs.** After a rewind, a checked item keeps its check and exports its latest content even if it moved. If its ID disappears, the check is dropped. A replacement with a different ID starts unchecked. The same rules apply to Shift-click ranges and Invert.

When the conversation only grows at the end, the default selection, All, Questions Only and Answers Only automatically include matching new items. Once you edit the selection by hand, you choose which new items to include.

If an update fails, click Refresh to try again. The app remembers the source, expanded projects, format and single-conversation content options. Export selections start empty on each launch.

#### Default file names

The selected conversations determine the file name. The timestamp uses local time in `YYYYMMDDHHMMSS` format. The source name is `ChatGPT`, `Claude` or `Antigravity`.

| Selection | Example |
|---|---|
| One conversation | `Wallpaper cropping_20261223154000.md` |
| Several conversations in one project | `Claude_session_history_tool_20261223154000.json` |
| Several conversations under `headless` | `ChatGPT_headless_20261223154000.csv` |
| Several projects in one app | `Antigravity_20261223154000.txt` |

### Export formats

Single conversations keep their original formats. For batches, Markdown and Text give each conversation its own heading and metadata. JSON contains an array of conversation objects. CSV uses one header with six extra columns (`source`, `project`, `session_id`, `session_title`, `workspace` and `warnings`). Any reader warnings appear with the affected conversation.

| Format | Contents |
|---|---|
| Markdown | A conversation info table first, then Question N and Answer N sections in order. Commands go in code blocks, file changes in diff blocks, reasoning in block quotes, and tool output in collapsible sections. |
| JSON | All three sources share one structure (`format_version` 1). Each conversation object holds its metadata and `blocks`. Each question or answer has `entries` with the fields `role`, `category`, `title`, `text`, `output` and `attributes`. Sub-agent conversations go in `children`. |
| CSV | One row per item, saved as UTF-8 with BOM so Excel and Numbers display non-ASCII text correctly. Sub-agent items get rows of their own; `depth` (nesting level) and `parent` (the owning item) show how they nest. |
| Text | Plain text. Sub-agent conversations are indented. |

### Interface language

1. Open Settings… (⌘,) and under Language set Interface language to System, 繁體中文 (Traditional Chinese), English, Español (Spanish), Deutsch (German), Français (French), 日本語 (Japanese) or 한국어 (Korean).
2. Text in the app and labels in exported files switch right away. The menu bar, window titles and other text supplied by macOS switch after you reopen the app.
3. System picks the first supported language in the preferred-language order of macOS (System Settings → General → Language & Region), and English when none is supported.

Conversation content itself is never translated; only the text the app writes changes.

### App icons

| Graphite Export (default) | Chat to Document | Timeline Select | Mono Layers |
|:---:|:---:|:---:|:---:|
| <img src="docs/images/icon-graphite.png" width="80" alt="Graphite Export"> | <img src="docs/images/icon-document.png" width="80" alt="Chat to Document"> | <img src="docs/images/icon-timeline.png" width="80" alt="Timeline Select"> | <img src="docs/images/icon-layers.png" width="80" alt="Mono Layers"> |

**How to change the icon:**
1. In the menu bar, open the app menu (SessionHistoryExporter) and choose Settings… (⌘,).
2. Click the icon you like. The Dock icon changes at once.
3. Finder and Launchpad update a little later. Launchpad caches icons; if it does not update, log out and back in.
4. To go back, choose Graphite Export.

**Technical note:**
- A custom icon is stored inside the app.
- After you pick a non-default icon, `codesign --verify` reports that the app's contents changed. This does not stop the app from running.
- The build script handles this when you rebuild, and the app applies your chosen icon again at its next launch.

### Privacy and security

- The app contains no networking code, so it sends your data nowhere.
- It reads only the conversation data listed in the table above. It never reads sign-in credentials; for example, it does not read these files:
  - `~/.codex/auth.json`
  - `~/.claude/.credentials.json`
  - the OAuth token files in `~/.gemini`
- How databases are read:
  - The app first copies a snapshot into a temporary folder. The copy uses APFS cloning, so it takes almost no space.
  - It deletes the snapshot after reading.
  - The original data is never modified, and the app never competes with a running app for the same file.
- Export files are written only where you choose.
- Batch exports include complete tool output and file changes. Review them for sensitive information before sharing.

### Advanced settings (environment variables)

| Variable | Purpose | Default |
|---|---|---|
| `CODEX_HOME` | Codex folder | `~/.codex` |
| `CODEX_SQLITE_HOME` | Folder of the Codex databases | Same as `CODEX_HOME` |
| `CLAUDE_CONFIG_DIR` | Claude Code config folder. When set, only this folder is read | `~/.claude` and `~/.config/claude` |
| `ANTIGRAVITY_HOME` | Antigravity folder. When set, only this folder is read | `antigravity`, `antigravity-ide` and `antigravity-cli` in `~/.gemini` |
| `SESSION_EXPORTER_WORKERS` | Maximum number of parallel readers. Batches also adjust to available memory and process up to three conversations at a time | CPU cores minus reserved cores, at least 1 |
| `SESSION_EXPORTER_RESERVED_CORES` | Cores kept free for other apps | `6` |

An app opened from Finder or Launchpad cannot see environment variables set in Terminal. To use these settings, run the program inside the app from Terminal, for example:

```bash
CODEX_HOME=/path/to/codex /Applications/SessionHistoryExporter.app/Contents/MacOS/SessionHistoryExporter
```

### Known limitations

- **Data formats may change:** none of the three tools documents its local data format, so an app update can change it.
  - When the format does not match, this tool stops reading and says the data format differs from the supported version, instead of exporting content that may be wrong.
- **Older app versions:** some content cannot be exported; see [Conversations from older app versions](#conversations-from-older-app-versions).
- **Codex sub-agents:** the Codex database does not contain every sub-agent conversation. For one that is missing, the export only lists its name and says so.
- **Forked Codex conversations:** a conversation forked from another one is exported only from the fork on. Export the original conversation for the earlier part.
- **Claude's Workflow tool:** the conversations of agents it starts are not exported.
- **Antigravity:** its data format was worked out from local data, so it is the source most likely to break after an app update.
- **Images:** they are not embedded in exports; they are marked "[Image]" (「[圖片]」 in Chinese).
- Each export can span multiple projects in a single app.
- **Interface language:** Simplified Chinese and languages other than the seven above are not available. With System chosen, the app shows English when none of your preferred languages is supported.
- **Notarization:** the app is not notarized by Apple, so the first launch has to be allowed by hand; see [First launch](#first-launch).

### Development

```text
Sources/SessionHistoryCore       Sources, data model and exporters (no UI, testable on its own)
Sources/SessionHistoryUI         SwiftUI interface, icon drawing and switching
Sources/SessionHistoryExporter   App entry point
Tests/SessionHistoryCoreTests    Unit tests (Swift Testing)
Tests/SessionHistoryUITests      Project expansion, selection, refresh and export tests
scripts/build_app.sh             Builds the .app; --install installs it to /Applications
scripts/app_copies.sh            Shared by the build and packaging scripts: deletes staged apps, checks for other registered copies
scripts/package_release.sh       Signs the built .app, packs it into the release ZIP and prints its SHA-256
scripts/release_signing.py       Creates the release signing certificate and signs releases with it
scripts/registered_copies.swift  Lists other copies of the app registered with macOS; run by the build and packaging scripts
scripts/render_icons.sh          Regenerates packaging/AppIcon.icns and the icon previews in docs/images
packaging/                       Info.plist, the bundled icon, localized app names (*.lproj) and the certificate's public fingerprint
```

Common commands:

```bash
swift build
```

```bash
swift test
```

```bash
open Package.swift
```

- `open Package.swift` opens the whole project in Xcode, where SwiftUI previews work.
- Run `SESSION_EXPORTER_STRESS_TEST=1 swift test --filter BatchExporterTests` to export 51 synthetic conversations into a temporary JSON file of about 420 MiB. The test reports the initial worker limit, export size and peak memory usage of the test process.
- **Adding a source:** implement the `SessionSource` protocol (`listSessions()` and `loadTranscript(for:)`), then add it to `AppModel.defaultSources()`.
- **Changing an icon:** after editing `Sources/SessionHistoryUI/Icons/AppIconArtwork.swift`, run `scripts/render_icons.sh` to update the bundled icon and the previews.
- **Interface text:** every piece of text is written with `tr("中文", "English")`, which keeps Chinese and English together (defined in `Sources/SessionHistoryCore/Support/Localization.swift`). Spanish, German, French, Japanese and Korean are in `Translations.swift` in the same folder, looked up by the English text, with inserted values written as `{1}`, `{2}`. Change all seven languages when you add or edit text; a test fails when one is missing.
- **Releasing a new version:**
  1. Change `CFBundleShortVersionString` and `CFBundleVersion` in `packaging/Info.plist`.
  2. Run `scripts/build_app.sh`, then `scripts/package_release.sh`.
  3. Create the tag `vX.Y.Z` and a GitHub Release with `SessionHistoryExporter-X.Y.Z.zip` attached.
  4. Once a stable release is published, the workflows in `.github/workflows` ask [homebrew-tap](https://github.com/hawkiyc-research/homebrew-tap) to verify it and update its version. Without the repository variable `TAP_APP_CLIENT_ID`, this notice is skipped.
- **The release signing certificate:**
  - Every release has to be signed with the same self-signed certificate; otherwise users have to allow the app again after updating. `scripts/package_release.sh` stops when the certificate is missing and never falls back to another signature.
  - The private key is stored encrypted in `~/.release-signing/SessionHistoryExporter.p12` (read-only and locked against accidental deletion), and its password is in the login keychain. Git only holds the public fingerprint, `packaging/ReleaseSigner.sha256`.
  - Back up the key file and its password. A lost key cannot be recreated, and a new certificate makes every user allow the app once more.
  - To publish releases of a fork, delete `packaging/ReleaseSigner.sha256`, then run `scripts/release_signing.py init` once to create your own certificate.

### License

This project is released under the MIT License. See [LICENSE](LICENSE).

ChatGPT, Codex, Claude, Claude Code and Antigravity are trademarks of their respective owners. This is an independent tool, not affiliated with those companies.
