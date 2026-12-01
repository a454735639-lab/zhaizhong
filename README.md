# 债重查询

催收/档案岗的内部 iOS App：把「已登记名单（总表）」Excel 导入手机，离线查询客户的合同档案状态（26 项材料是否归档、有无漏签、柜子在哪）。

- 纯离线：不联网、不上报，没有账号体系
- 名单落在 `Application Support/Zhaizhong/records.json`，`CompleteFileProtection` + 不进 iCloud/iTunes 备份
- iOS 16+，SwiftUI，无第三方依赖（zip / xlsx 读写都是自己手写的）

## 本地构建

```bash
brew install xcodegen
xcodegen generate
open Zhaizhong.xcodeproj
```

`Zhaizhong.xcodeproj` 是 XcodeGen 从 `project.yml` 生成的产物，**不进库**——改工程设置请改 `project.yml` 再重新生成。

命令行出包（不签名）：

```bash
xcodebuild -project Zhaizhong.xcodeproj -scheme Zhaizhong \
  -sdk iphoneos -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

推 `main` 分支时 `.github/workflows/build-ipa.yml` 会自动出无签名 IPA（Artifacts 里下载 `Zhaizhong-ipa`），自己做签名后安装。

## 数据格式

导入的 xlsx 需要能找到「已登记名单（总表）」工作表（找不到就用第一个），**共 39 列**：

| 位置 | 列 |
|---|---|
| 0–7 | 序号 / 姓名 / 区域 / 按揭员 / 区域总 / 在库状态 / 进件时间 / 档案状态 |
| 8–33 | 26 项材料（借据、借款合同、费用明细表 … 借款协议） |
| 34–38 | 柜子编号 / 结清日期 / 是否含有"/" / 缺件标记 / 合同编号 |

- 表头行在前 50 行内自动定位（挑核心列名命中最多的一行），数据从表头下一行开始
- **列按列名认领，不按位置**：表头会先归一化（全半角括号/引号、去掉「（3份）」这类份数后缀）再做精确匹配，匹配不上退化为「包含」匹配，最后才按位置回填 —— 中间插一列不会让后面整体错位
- 材料格里出现「漏 / 未签 / 未按手印 / 签错」等词判为异常
- 姓名列为空的行不导入

导入是**一笔事务**：先写 `records.tmp.json` → 旧文件留档成 `records.prev.json` → 换上新文件。条数比上一版少一半以上时会先弹确认；「数据」页可以一键回滚到上一版。

## 目录

```
Zhaizhong/             App 源码
  App.swift            Store：持久化 / 派生计算 / 导入导出流水线
  Models.swift         Record、Dataset、26 项材料目录
  Views.swift          三个 Tab + 详情页
  ImportParser.swift   xlsx → Record（表头定位 / 列位解析）
  XLSX.swift / Zip.swift           xlsx 读（zip + xml）
  XLSXWriter.swift / ZipWriter.swift  xlsx 写（deflate + store 兜底）
  Theme.swift / ScrollProbe.swift 视觉与滚动探针
tools/                 离线校验脚本（Python，需 openpyxl）
  legacy/              历史一次性打补丁脚本，仅存档，不要再跑
```

## 隐私

仓库里**不要**提交任何 `.xlsx` 或 `records.json`——那是全量客户姓名与合同编号。`.gitignore` 已经挡住这两种文件。
