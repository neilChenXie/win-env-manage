# c-drive-folder-mover

把 C 盘上的大体积文件夹搬到其他盘，并在原位置留下目录链接，让 APP 察觉不到数据已经搬家。

## 用法

对助手说：「C 盘满了，帮我把 Edge 的数据搬走」，或「用 c-drive-folder-mover 迁一下 Chrome」。

首次运行会先问「C 盘的东西统一放到哪个目录」，答案写进本目录下的 `config.md`；之后每次迁移都按这个落点走。

## 工作原理

```
robocopy 复制到目标盘 → 校验文件数/字节数 → 原目录改名 xxx_bak → 原位置建 Junction
```

三步之后 APP 仍按原路径读写，实际数据在目标盘；确认 APP 正常后再删 `_bak`。

## 目录结构

| 文件 | 说明 |
| --- | --- |
| `SKILL.md` | 流程、铁律、APP 目录清单（持续维护）、排错表 |
| `config.example.md` | 配置模板（落点 + APP 迁移状态 + 迁移台账），首次运行据此生成 `config.md` |
| `config.md` | 个人落点 + APP 迁移状态 + 迁移台账，**本地生成，不入库** |
| `scripts/move-folder.ps1` | 复制 → 校验 → 改名 → 建链接 → 复验 |
| `scripts/remove-bak.ps1` | 三重守卫删除 `_bak` |
| `scripts/check-locks.ps1` | 查占用进程 |
| `scripts/scan-large-folders.ps1` | 扫 C 盘大目录，补充清单 |

## 前置条件

- Windows，PowerShell 7（`pwsh`）。
- 迁移时会弹一次 UAC：`/COPYALL` 需要「管理审核和安全日志」权限，必须提权执行，且要用**同一个账号**同意。

## 安全边界

- 复制校验不通过，脚本不会重命名原目录，可直接重跑。
- `_bak` 只有在你明确确认、并手动传入完整路径后才会删除。
- 回滚时只能用 `[System.IO.Directory]::Delete($link)` 删链接；在资源管理器里删 Junction 会连目标盘数据一起删掉。

## 参考资料

做法整理自：`D:\Chenxie\BaiduSyncdisk\20260918 软件使用RAG\windows\windows.md`
