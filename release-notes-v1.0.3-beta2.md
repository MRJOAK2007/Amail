## Amail v1.0.3-beta2

### 功能变更
- **「标红」→「星标」**：将 `flagged` 字段统一重命名为 `starred`，UI 图标、方法名、状态逻辑全部更新为 `Star` / `Unstar`，语义更清晰、操作更符合用户直觉。
- **美式英语优化**：所有英文文案全面升级为地道美式表达，包括：
  - `Flag` → `Star`
  - `Remove flag` → `Unstar`
  - `Mark all read` → `Mark all as read`
  - `Flagged {0} messages` → `Starred {0} messages`
  - `Removed flag from {0} messages` → `Unstarred {0} messages`

### 兼容性
- 数据兼容：旧版 `flagged=true` 的邮件在首次启动时自动迁移为 `starred=true`，无数据丢失。
- 签名一致：APK 使用与 v1.0.2 / v1.0.3 相同的签名密钥（SHA-256 `00d6…`），可直接覆盖安装。