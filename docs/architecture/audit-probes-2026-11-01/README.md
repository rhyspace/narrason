# 2026-11-01 审查复现包

本包独立于正常 App 测试。它断言应有行为，迁移前 5 个用例均失败；统一 Swift 后路由两项和模型校验三项应通过，人物改名和版本两项仍预期失败，用来保留审查问题的复现证据；不是新增的绿色回归测试。已修复的引擎用例已在正式 Core 测试中覆盖；其余修复后也应迁入所属模块测试。

```sh
swift test --package-path docs/architecture/audit-probes-2026-11-01
```

仅使用 mock Provider、假 Key、临时资料库。配置文件协调在测试 fixture 中关闭，未触碰用户活跃目录。Native mock 辅助代码取自现有 NativeEngineTests，仅用于本审查包。

| 用例 | 现有错误 |
| --- | --- |
| auditExplicitPersonaShouldBeatMarker | iOS 标记覆盖显式选择 |
| auditMarkerInFirst100CharactersShouldRoute | iOS 只认最开头标记 |
| auditDisabledModelMustBeRejectedBeforeNetwork | 禁用模型仍建连 |
| auditReaderOverlayShouldChangeExecutionRevision | 人物变更后 revision 不变 |
| auditPersonaRenameShouldUpdateHistoryIdentity | 完整历史包 voice 未随人物改名迁移 |

完整解释及建议顺序见[主审查报告](../app-audit-2026-11-01.md)。
