<!-- agy-automated-pr-review -->
### Blockers

<!--
Blockers MUST prevent the PR from being published/merged.
If no blockers are found, replace the numbered item with:
🟢 **None**: No blockers identified in this diff against `main`.
-->

1. 🔴 **<Short Title>**: <Clear, descriptive explanation of the blocking defect and exact file/line reference>
**Why it matters**: <Explain the correctness/concurrency/UI impact and why this prevents publishing>
**Suggested Fix**: <Concrete, actionable code or configuration fix>

### Issues

<!--
General issues do NOT prevent the PR from being published.
Severity stoplight:
- 🟢 Low impact
- 🟡 Medium impact
- 🔴 High impact (almost as bad as a blocker)
If no issues are found, replace the numbered item with:
🟢 **None**: No general issues identified.
-->

1. **<Short Title>**: <Short, descriptive explanation of the issue and exact file/line reference>
**Severity**: <🟢 / 🟡 / 🔴>
**Why it matters**: <Explain why this affects correctness, maintainability, or reliability>
**Suggested Fix**: <Concrete, actionable fix>

### Inefficiencies

<!--
Swift concurrency, Stockfish search caching, opening lookup, and SwiftUI rendering efficiency.
Severity stoplight: 🟢 Low impact | 🟡 Medium impact | 🔴 High impact
If no inefficiencies are found, replace the numbered item with:
🟢 **None**: No performance or concurrency inefficiencies identified.
-->

1. **<Short Title>**: <Short, descriptive explanation of the inefficiency and exact file/line reference>
**Severity**: <🟢 / 🟡 / 🔴>
**Why it matters**: <Explain the impact on responsiveness, memory, or CPU>
**Suggested Fix**: <Concrete optimization>

### Security

<!--
Secrets exposure, input validation, LLM tool-calling safety, and privacy.
Severity stoplight: 🟢 Low impact | 🟡 Medium impact | 🔴 High impact
If no security findings are found, replace the numbered item with:
🟢 **None**: No secrets or security vulnerabilities identified.
-->

1. **<Short Title>**: <Short, descriptive explanation of the security/privacy issue and exact file/line reference>
**Severity**: <🟢 / 🟡 / 🔴>
**Why it matters**: <Explain the security or privacy risk>
**Suggested Fix**: <Concrete remediation>

Model Used for Review: Gemini 4 Neon (Medium)
