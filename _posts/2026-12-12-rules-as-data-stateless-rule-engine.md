---
layout: post
title: "Rules as Data: Designing a Stateless Rule Engine"
description: "Why generic BRMS platforms are too heavy for simple boolean checks, and how to design a stateless rule engine that separates policy updates from software releases."
tags: ["software-engineering", "system-design", "architecture", "rules-engine"]
---

Business rules—such as access permissions, risk checks, or eligibility policies—often change faster than core application features. When rules are written as `if/else` conditions, each policy update requires a code change, review, test cycle, and deployment.

Configuration files help for individual thresholds, but policy combinations and new attributes can still require code releases. Teams facing this bottleneck often consider a full Business Rules Management System (BRMS). For a simple, single-pass `true` or `false` decision, that can trade slow deployments for substantial platform complexity.

A lighter alternative is to treat **rules as data and evaluation as a pure function**: store structured rule definitions, compile them into immutable Abstract Syntax Trees (ASTs), and evaluate pre-hydrated facts through a stateless function.

## The Release Bottleneck vs. Platform Bloat

Before looking at the internal design, it helps to compare where a stateless rule engine sits between hardcoded logic and a universal BRMS:

| Dimension | Hardcoded Conditionals | Universal Enterprise BRMS | Stateless Rule Engine |
| :--- | :--- | :--- | :--- |
| **Where logic lives** | Compiled application code | Vendor DSL or complex DMN tables | Structured rule data (JSON AST or sandboxed expressions) |
| **How rules change** | Full SDLC code release required | Heavy rule repository and governance workflow | Data update with validation and in-memory reload |

Many full BRMS platforms support stateful working memory and multi-fact inferencing. Firing one rule can change shared facts and trigger further rules in a chain.

Simple checks—such as Attribute-Based Access Control (ABAC) or eligibility screening—have no cascading state change. A stateful inference engine adds learning, memory, and debugging costs to a problem that usually needs only one pass over immutable facts.

## Inverting the Model: Rules as Data, Evaluation as a Pure Function

The main design shift is replacing mutable working memory with a clear boundary between **rule definition** (data) and **rule evaluation** (a pure function).

```text
[Policy Definition] ──> [Validator & AST Compiler] ──> [Immutable Rule AST]
                                                                │
[Domain Data] ────────> [Context Assembler] ──> [Immutable Facts] ──┼──> [Pure Evaluator] ──> true / false

```

In this design, the evaluation runtime works as a pure, deterministic function:

$$\text{Evaluate}(\text{ImmutableRuleAST}, \text{ImmutableFactContext}) \longrightarrow \texttt{true} \mid \texttt{false}$$

The evaluation path is stateless; policy storage, fact sources, and cache lifecycle remain stateful concerns. The output is intentionally a simple boolean. A reason code or matched-rule ID should be a separate output or audit record, not hidden evaluation state.

Removing mutable state from the evaluation path brings three clear benefits:

* **Thread-safe:** Immutable inputs can be evaluated concurrently without locks.
* **Predictable speed:** Evaluation performs no I/O and is bounded by the AST size and shape.
* **Easy to test:** Policy updates can be tested using plain JSON fact inputs in unit tests or admin preview tools before turning a rule version on.

## Logical Components Inside the Engine

A clean logical design separates rule authoring, fact preparation, and tree evaluation into distinct steps inside the application boundary.

### 1. Rule Representation and AST Compilation

To avoid running unsafe scripts on hot request paths, rules are saved as structured data. Depending on who writes the policies, teams usually pick one of two formats:

* **Structured Condition Trees (JSON DSL):** Rules are saved as nested logical nodes (`AND`, `OR`) and leaf comparison nodes (`field`, `operator`, `value`). This format is easy to validate statically and maps cleanly to admin rule-builder forms.
* **Sandboxed Expression Languages:** Lightweight expression engines (such as Google CEL or restricted expression evaluators) allow short math and boolean strings while blocking reflection, system calls, and unbounded execution.

Raw rule text should not be parsed on every request. When a policy becomes active, compile it once into an in-memory **Abstract Syntax Tree (AST)**.

For an ABAC access check on a user profile, a structured rule definition looks like this:

```json
{
  "schema_version": "1.0",
  "policy_code": "INTERNAL_PORTAL_ACCESS",
  "version": 3,
  "status": "ACTIVE",
  "expression": {
    "logical_operator": "AND",
    "conditions": [
      {
        "field": "user.is_active",
        "operator": "EQUALS",
        "value": true
      },
      {
        "field": "user.email",
        "operator": "ENDS_WITH",
        "value": "@company.com"
      },
      {
        "logical_operator": "OR",
        "conditions": [
          {
            "field": "user.role",
            "operator": "IN",
            "value": ["ADMIN", "SECURITY_OFFICER"]
          },
          {
            "field": "user.ip_address",
            "operator": "STARTS_WITH",
            "value": "10.24."
          }
        ]
      }
    ]
  }
}

```

### 2. The Fact Hydration Boundary

Letting the evaluator fetch missing data creates unpredictable latency and can turn a rule into an N+1 query problem. Use a strict two-step boundary:

1. **Context Hydration:** Gather domain attributes, normalize types, and flatten nested objects into an immutable key-value map.
2. **Zero-I/O Evaluation:** The evaluator reads only this map; it performs no database or network calls.

For example:

```text
Input User Profile:
{
  "user": {
    "email": "sara@company.com",
    "role": "ENGINEER",
    "ip_address": "10.24.8.42",
    "is_active": true
  }
}

Flattened Fact Map:
"user.email"      -> "sara@company.com"
"user.role"       -> "ENGINEER"
"user.ip_address" -> "10.24.8.42"
"user.is_active"  -> true

```

Hydration and type normalization remain application responsibilities. The evaluator must never perform lazy lookups.

### 3. Field-First Lookup and Short-Circuit Evaluation

During evaluation, every leaf condition looks up the target field key from the flattened fact map first ($O(1)$ lookup) before checking the operator or target value. Parent logical nodes use standard short-circuiting—stopping right away on the first `false` child in an `AND` branch, or the first `true` child in an `OR` branch.

```text
function evaluate(node, facts):
    if node.type == "LOGICAL":
        if node.operator == "AND":
            for child in node.children:
                if evaluate(child, facts) == false:
                    return false
            return true

        if node.operator == "OR":
            for child in node.children:
                if evaluate(child, facts) == true:
                    return true
            return false

    if node.type == "CONDITION":
        // 1. Resolve field from pre-hydrated facts first
        fact_value = facts.get(node.field)

        // 2. Handle missing or null attributes according to policy
        if fact_value is null:
            return false

        // 3. Guard against unexpected runtime value types
        if not is_compatible_type(fact_value, node.expected_type):
            return false

        // 4. Execute type-safe basic operator comparison
        return compare(fact_value, node.operator, node.value)

    // Fail closed on unknown AST node types
    return false

```

For Sara's fact map, `is_active` and the company email pass. The role check fails, but the office IP check passes, so the `OR` branch and the top-level `AND` return `true`. If `is_active` were missing, its leaf would fail closed and short-circuit the evaluation.

## 4 Logical Guardrails for Safe Execution

Letting policy admins update logic bypasses normal compilation and CI checks, so production use needs four guardrails:

1. **Publish-time validation:** Reject unknown fields, unsupported operators, incompatible values or types, and excessive nesting.
2. **Execution sandboxing:** Allow only deterministic comparisons and simple boolean or numeric operations. Block reflection and unbounded loops or comprehensions, and enforce resource and depth limits.
3. **Missing-value policy:** Missing, `null`, and wrong-type facts must not silently become valid values. Choose an explicit fail-open, fail-closed, or indeterminate result for each domain.
4. **Immutable versioning:** Never edit an active AST. Compile each policy version into a new object and atomically replace the active pointer. Requests keep reading the old AST safely until the swap completes.

## Policy Lifecycle and Multiple-Rule Decisions

A practical lifecycle separates policy work into explicit stages:

```text
Draft -> Validate -> Preview -> Approve -> Activate -> Monitor -> Roll Back

```

Drafting restricts schema and operators, validation checks the expression, and preview tests it before activation. Separate permissions for editing, approval, and publication reduce accidental changes. Record the author, approver, version, and activation time.

Keep the previous compiled AST for rollback and retain archived versions according to a documented audit policy. For systems with several active policies, define precedence explicitly—first-match, deny-overrides, allow-overrides, or priority order—and test interactions between rules.

## When This Pattern Fits (and Trade-Offs)

Every architecture involves clear trade-offs. In general, a stateless rule engine is a strong fit when:

* Decisions follow a simple, single-pass boolean check (`(Facts, Policy) -> Boolean`) such as ABAC permissions, eligibility screening, or feature checks.
* Policies change often enough that waiting for code releases slows down the business.
* Evaluation runs on low-latency request paths that need fast in-memory execution without external I/O.
* Every decision must be auditable by saving the exact `policy_code`, `version`, and relevant input facts used at evaluation time.

Audit records may contain PII or security-sensitive facts. Store only what is necessary, apply redaction and least-privilege access, and use bounded retention.

It is usually **not** the right choice when business logic needs multi-pass forward-chaining inferencing (where rule outputs change shared facts to trigger more rules), complex event handling, visual drag-and-drop workflow authoring, or decisions that span long-running human approvals better handled by a workflow engine.

## Final Thoughts

Treating rules as data and evaluation as a pure function lets each layer do what it does best. Policy definitions live as versioned, validated master data, while an immutable in-memory AST evaluates pre-hydrated facts at high speed with zero side effects.

A heavy enterprise BRMS is not always necessary to separate business policy from application code. Matching the engine design to a simple boolean check keeps policy logic testable, auditable, and calm to operate in production.
