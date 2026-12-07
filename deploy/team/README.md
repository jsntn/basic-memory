# Team Basic Memory — 集中式团队记忆库

用 Docker 跑你打过补丁的 Basic Memory（`deploy/team-server` 分支），所有 MCP 工具通过
`streamable-http` 暴露，由一个共享 Bearer token 保护，TLS 和网络边界交给反向代理。

```
Claude Code / Codex / Cursor
        │  https://memory.example.com/mcp
        ▼
   Caddy (TLS)  ──►  127.0.0.1:8000
                        │
                        ▼
              basic-memory-team 容器
                 ├── /data/notes            ← 团队 Markdown 笔记（唯一真相）
                 └── /data/state            ← config.json + memory.db + 模型缓存
```

## 为什么是这个形态

| 目标 | 做法 |
|---|---|
| 团队共享同一个知识库 | 一个共享项目（默认 `team`），`--project team` 固定，避免写到别的项目 |
| 免打包、可回滚 | 容器镜像；升级就是换 tag，回滚就是换回来 |
| 一条命令验证 | `verify.sh` 检查无 token/错 token/对 token 三种结果 |
| 数据可控 | 笔记是普通 markdown，卷里可直接看、可直接备份 |

**一个实例，一个写入者。** SQLite 是单写者模型；再叠加一个容器共享同一个库，只会
带来锁竞争和两个 watcher 抢文件。要横向扩展就先切 Postgres（见下文），不要直接跑副本。

## 快速开始

这些文件要放在仓库的 `deploy/team/` 下（`compose.yaml` 的 build context 是仓库根目录）。

```bash
# 1. 生成 token
openssl rand -hex 32

# 2. 配置
cp deploy/team/.env.example deploy/team/.env
$EDITOR deploy/team/.env          # 填入 token 和 notes 路径

# 3. 构建并启动（在仓库根目录，且当前分支含鉴权补丁）
docker compose -f deploy/team/compose.yaml up -d --build

# 4. 验证
export BASIC_MEMORY_MCP_AUTH_TOKEN='<同一个 token>'
deploy/team/verify.sh
```

期望输出：

```
no token     -> 401 (want 401)
wrong token  -> 401 (want 401)
right token  -> 200 (want 200)
OK: endpoint is reachable and gated
```

## 客户端配置

```json
{
  "mcpServers": {
    "team-memory": {
      "type": "http",
      "url": "https://memory.example.com/mcp",
      "headers": { "Authorization": "Bearer <token>" }
    }
  }
}
```

工具名仍是 `bm_search` / `bm_write` / `bm_read` 这一套，因为团队库是**一个项目**：
模型不需要在同名工具之间做选择。如果以后要分域（`eng`、`product`），它们会是同一个
服务里的不同 `project` 参数值，而不是第二个 MCP server。

## 反向代理

`Caddyfile` 已给出最小配置（TLS + `flush_interval -1`，SSE 必须关缓冲）。

鉴权有两种设计，二选一：

| 设计 | 谁校验 | 能否区分人 | 代价 |
|---|---|---|---|
| A. 共享 Bearer token（默认） | 应用内 | 不能 | 撤销要全员换 token |
| B. 反代 per-user 凭据 | Caddy `basic_auth` | 能在代理日志里区分 | 应用 token 留空，需设 `BASIC_MEMORY_ALLOW_NO_TOKEN=1` |

**注意**：无论哪种，笔记本身都不记录作者。要做到「谁写的哪条记忆」，要么把
`author` 写进 frontmatter（靠团队约定），要么按人分项目。这是产品边界，不是配置能解决的。

## 数据与备份

| 路径 | 内容 | 备份方式 |
|---|---|---|
| `/data/notes`（宿主目录） | Markdown 笔记，唯一真相 | tar，或放进 git 定期提交 |
| `/data/state`（命名卷） | `config.json`、`memory.db`、fastembed 缓存 | `VACUUM INTO` 快照 |

宿主侧的 notes 目录默认是 compose 文件旁的 `deploy/team/team-notes/`（可用 `.env` 的
`BASIC_MEMORY_NOTES_DIR` 覆盖）。容器以 UID 1000 运行；目录若由 Docker 自动创建，属主是
root，首次注册或写笔记会失败。首次部署前先建好并改属主：

```bash
mkdir -p deploy/team/team-notes
sudo chown -R 1000:1000 deploy/team/team-notes
```

```bash
# 每天一次
deploy/team/backup.sh /var/backups/basic-memory
```

恢复：

```bash
# 停容器但不要 down：cp 需要容器存在，也不能覆盖正在使用的 SQLite
docker compose -f deploy/team/compose.yaml stop basic-memory
# 1) 把 notes tar 解到 .env 的 BASIC_MEMORY_NOTES_DIR（默认 deploy/team/team-notes）
# 2) 可选：把 memory-*.db 复制回卷里；数据库是派生态，跳过则启动时从笔记重建
docker compose -f deploy/team/compose.yaml cp memory-20261202-030000.db basic-memory:/data/state/memory.db
docker compose -f deploy/team/compose.yaml up -d
```

数据库只是派生态：即使丢了，删掉 `memory.db` 后重启，服务会从笔记重建索引
（语义向量需要重算，见下）。

## 语义搜索

默认用本地 fastembed，模型首次使用时下载到 `/data/state/fastembed_cache`（约 100–500MB）。
建议部署后预热一次，避免队友第一次搜索等下载：

```bash
docker compose -f deploy/team/compose.yaml exec basic-memory \
  basic-memory reindex --embeddings --project team
```

容器没有出网能力时，改用 OpenAI embedding（`BASIC_MEMORY_SEMANTIC_EMBEDDING_PROVIDER=openai`
+ key），或把预下载的缓存卷挂进 `/data/state/fastembed_cache`。

## 升级与轮换

```bash
# 升级：改代码 → 重建镜像 → 滚动重启（只有一个实例，中断几秒）
git switch deploy/team-server && git pull
docker compose -f deploy/team/compose.yaml up -d --build

# 轮换 token：改 .env 后重启，然后通知所有客户端更新
docker compose -f deploy/team/compose.yaml up -d
```

## 何时切 Postgres

满足任一条件就该切（`compose.yaml` 里有被注释的两行环境变量）：

- 需要跑两个以上实例（读扩展、零停机升级）；
- 团队规模让 SQLite 的写等待变得可见；
- 需要把派生态放到共享存储上。

笔记仍然是 `/data/notes` 上的文件；Postgres 只替换派生索引。

## 已知边界

- **无按人身份**：共享 token 只能说明「是团队部署」，不能说明「是谁」。
- **单实例**：见上。
- **`--host 0.0.0.0` 是容器内必须的**，日志里每次启动会打印一条警告——那是给「裸绑定公网」准备的提示，这里端口只映射到 `127.0.0.1`。
- **AGPL-3.0**：修改版分发给团队以外的人需要提供源码；同法人内部使用通常不算分发。
