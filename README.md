# 论文研究与对话同步仓库 (`lumen-drift`)

本仓库用于集中备份与跨设备同步 **越南电子制造业与贸易政策不确定性（TPU）论文** 的研究工程与 Antigravity 对话记录。

> **隐私提示**：当前 GitHub 仓库 `lidabai8023/lumen-drift` 如果处于 **Public（公开）** 状态，推送后其他人可以查看仓库内容；如仅用于个人同步，建议在 GitHub 仓库的 **Settings -> Danger Zone -> Change repository visibility** 中将其改为 **Private**。

## 目录结构

| 路径 | 说明 |
| :--- | :--- |
| `research/vietnam-tpu-electronics-research/` | 论文研究主工作区镜像（`研究总文档.md`、`scripts/`、`data/`、`output/`，自动排除 `.venv`） |
| `chats/409b33cc-4557-4c98-9ee6-cdf6a5571b9c/` | 前期论文对话（《贸易政策不确定性对越南电子制造业影响研究》）产物与导出记录 |
| `chats/9d645e32-3410-4e7a-969c-3dac659da281/` | 当前论文对话（《Vietnam Electronics Trade Policy Uncertainty》）产物、Stata/Python 临时脚本及导出记录 |
| `chats/*/CONVERSATION.md` | 从完整对话日志自动转换的可读版 Markdown 对话记录 |
| `antigravity-state/` | 对应会话的 SQLite 数据库安全快照（`.db`）与标注文件（`.pbtxt`），用于换机恢复 Antigravity 原生会话 |
| `sync_config.json` | 同步配置清单（可自行追加新的对话 ID 或研究目录） |
| `sync.bat` / `sync.ps1` | Windows 一键同步脚本 |

## 一键手动同步

- **双击运行**：直接双击仓库根目录下的 `sync.bat`
- **命令行运行**：
  ```powershell
  .\sync.ps1
  # 或自定义提交说明：
  .\sync.ps1 -Message "sync: 更新实证稳健性检验与对话"
  ```

同步脚本会自动执行以下操作：
1. 增量镜像研究目录（跳过 `.venv` 与缓存文件）和两个论文对话目录；
2. 更新可读版 `CONVERSATION.md`；
3. 使用 SQLite 在线备份接口安全快照会话数据库（避免直接复制运行中的 WAL 文件损坏数据）；
4. 检查远端更新并 `git add -A && git commit && git push origin main`。

## 追加同步其他对话

只需编辑 `sync_config.json`，在 `conversations` 数组中添加新的 `{ "id": "<conversation-id>", "title": "<标题>" }`，再运行 `sync.bat` 即可。

## 在新电脑恢复 Antigravity 会话

1. 克隆本仓库：`git clone git@github.com:lidabai8023/lumen-drift.git`
2. 先**完全退出**新电脑上的 Antigravity 客户端；
3. 按需将以下目录复制回新电脑的 `%USERPROFILE%\.gemini\antigravity\`：
   - `chats/<id>/`（除 `CONVERSATION.md` 外） -> `~/.gemini/antigravity/brain/<id>/`
   - `antigravity-state/conversations/<id>.db` -> `~/.gemini/antigravity/conversations/<id>.db`
   - `antigravity-state/annotations/<id>.pbtxt` -> `~/.gemini/antigravity/annotations/<id>.pbtxt`
   - `research/vietnam-tpu-electronics-research/` -> `~/.gemini/antigravity/scratch/vietnam-tpu-electronics-research/`
4. 重新打开 Antigravity 即可继续查看或接着对话研究。
