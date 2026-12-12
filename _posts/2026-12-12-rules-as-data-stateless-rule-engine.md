---
layout: post
title: "Rules as Data: Designing a Stateless Rule Engine"
description: "Why generic BRMS platforms are too heavy for simple boolean checks, and how to design a stateless rule engine that separates policy updates from software releases."
tags: ["software-engineering", "system-design", "architecture", "rules-engine"]
---

Business rules change more often than application features.

For example, a company may need to change customer eligibility, access permissions, pricing conditions, or transaction limits. These changes should not always require a new application release.

One common approach is to put conditions directly in the code using `if/else` statements. This works well for simple cases, but becomes harder to maintain when rules change frequently.

Another option is to use a Business Rules Management System (BRMS). However, a full BRMS can be too complex for applications that only need to evaluate conditions.

There is another approach: **store rules as data and evaluate them using a stateless rule engine.**

## 1. The Basic Idea

The main idea is to separate business rules from application code.

A rule is stored as a structured definition. The application loads this definition and compiles it into an internal structure that can be evaluated efficiently.

The process has three main steps:

1. **Rule Definition** – Business rules are stored as structured data or expressions.
2. **Rule Compilation** – The definition is validated and converted into an internal representation, such as an Abstract Syntax Tree (AST).
3. **Rule Evaluation** – The engine evaluates the compiled rule against input facts.

The overall flow looks like this:

```text
Business Rule
     |
     v
 Rule Definition
     |
     v
Validation & Compilation
     |
     v
 Compiled AST
     |
     v
 Stateless Evaluation
     |
     v
Decision + Reason
```

The important part is that the rule definition can change without changing or redeploying the application code.

## 2. Define Rules as JSON

A rule can be represented using a simple JSON structure.

For example, imagine a rule that allows a transaction only when the customer is active and the transaction amount is below a certain limit.

```json
{
  "operator": "ALL",
  "conditions": [
    {
      "field": "customer.status",
      "operator": "EQUALS",
      "value": "ACTIVE"
    },
    {
      "field": "transaction.amount",
      "operator": "LESS_THAN",
      "value": 10000000
    }
  ]
}
```

The `operator` field controls how the conditions are combined.

- `ALL` means every condition must be true.
- `ANY` means at least one condition must be true.

We can also support nested conditions. For example, a transaction may be allowed when the customer is active and either belongs to a trusted group or has special approval.

```json
{
  "operator": "ALL",
  "conditions": [
    {
      "field": "customer.status",
      "operator": "EQUALS",
      "value": "ACTIVE"
    },
    {
      "operator": "ANY",
      "conditions": [
        {
          "field": "customer.group",
          "operator": "EQUALS",
          "value": "TRUSTED"
        },
        {
          "field": "transaction.approved",
          "operator": "EQUALS",
          "value": true
        }
      ]
    }
  ]
}
```

Using fixed field names makes the JSON structure easier to define, validate, document, and maintain.

The rule definition is then compiled into an AST. During compilation, the engine can perform several checks:

- Validate the JSON structure.
- Check whether the operators are supported.
- Check whether field types are compatible with the operators.
- Convert the definition into an internal structure ready for evaluation.

This validation should happen before a rule becomes active, not every time the rule is evaluated.

## 3. Support Expression-Based Rules

JSON is useful for APIs, configuration, and visual rule builders. However, writing deeply nested JSON can become difficult when rules contain many conditions.

An alternative is to support an expression language such as [**Common Expression Language (CEL)**](https://cel.dev).

For example, the same business rule can be written as:

```text
customer.status == "ACTIVE" &&
(
    customer.group == "TRUSTED" ||
    transaction.approved == true
) &&
transaction.amount < 10000000
```

This is easier to read and write, especially for developers who are familiar with programming expressions.

The important thing is that CEL does not need to become the rule engine itself.

We can use CEL as an alternative input format and convert its parsed AST into our own canonical AST.

```text
       Rule Definition
              |
       +------+------+
       |             |
       v             v
    JSON DSL        CEL
       |             |
       v             v
    Parser       CEL Parser
       |             |
       +------+------+
              |
              v
        Canonical AST
              |
              v
       Stateless Engine
```

This approach keeps the internal engine independent from the expression syntax.

The canonical AST remains the main format used for validation, evaluation, versioning, and explanation.

Not every CEL feature needs to be supported. We can define a supported subset and reject expressions that cannot be represented by our internal structure. This prevents different expression formats from producing unexpected evaluation results.

## 4. Separate Facts from Rule Evaluation

The rule engine should not be responsible for retrieving data.

For example, a rule may need customer status, transaction amount, account type, or user roles.

The application should prepare this information before calling the engine. I call this process **fact hydration**.

```text
Application
    |
    v
Load Required Data
    |
    v
Build Facts
    |
    v
Rule Engine
    |
    v
Decision
```

The engine only receives the facts it needs.

It should not call a database, REST API, or external service during evaluation.

Fact hydration should also apply schema-defined normalization before evaluation. For example, case-insensitive identifiers such as email addresses can be canonicalized, and numeric inputs should be converted to their declared types. Invalid types should be rejected rather than silently coerced.

This separation keeps the evaluator simple and predictable. It also makes the engine easier to test because the same facts and rules should always produce the same result.

## 5. Stateless Rule Evaluation

The evaluator should be a pure function:

```text
Evaluate(ImmutableRuleAST, ImmutableFactContext) -> EvaluationResult
```

It receives a compiled rule and a set of facts, then returns an evaluation result.

The result should contain more than just `true` or `false`. It should also explain why the rule matched or failed.

For example:

```json
{
  "matched": false,
  "reason": {
    "operator": "ALL",
    "conditions": [
      {
        "field": "customer.status",
        "matched": true
      },
      {
        "field": "transaction.amount",
        "matched": false,
        "expected": "< 10000000",
        "actual": 15000000
      }
    ]
  }
}
```

This is a simplified example. For nested conditions, the reason should preserve the evaluation tree so we can understand which conditions passed or failed.

The evaluator does not keep business state between requests. It does not modify the rule or the input facts.

This gives us several benefits:

- The evaluator is thread-safe when its inputs are immutable.
- The same input produces the same result.
- Unit testing is straightforward.
- Multiple requests can evaluate the same rule concurrently.
- Decisions are easier to debug and explain.

The evaluator itself can remain small. Most of the complexity belongs in rule validation, compilation, and management.

## 6. Apply Rule Changes in Near Real Time

One important requirement is that business rule changes should not require an application deployment.

When a business user updates a rule, the system should make the new version available to running application instances as soon as possible.

A practical approach is to compile the new rule and replace the currently active version.

For each application instance, the process looks like this:

1. Receive a new rule definition or update notification.
2. Validate and compile it into a new immutable AST.
3. Replace the active AST atomically.
4. New evaluations use the new version.

The old AST can continue serving requests that were already evaluating it. New requests use the new version.

In a distributed environment, each instance needs to receive the update. A notification mechanism can help propagate changes quickly, while periodic version checking can act as a fallback in case an instance misses a notification.

This means different instances may briefly use different rule versions during propagation. The system should track the active version on each instance and provide visibility into update status.

If a requested rule has no active compiled version in memory, the engine should return an explicit configuration error rather than a normal non-match. The caller should fail closed and avoid granting the requested operation.

The important point is that **business rule changes are independent of application deployment and become active in near real time.**

## 7. Rule Management and Versioning

Runtime safeguards govern how loaded rules are evaluated; a separate lifecycle governs how people change, approve, and activate rules over time.

Although the evaluator is stateless, rule management still needs to handle the rule lifecycle.

A simple lifecycle could be:

```text
Draft
  |
  v
Validate
  |
  v
Preview
  |
  v
Approve
  |
  v
Activate
  |
  v
Monitor
  |
  v
Rollback (if needed)
```

Each rule version should be immutable once activated.

This helps us answer important questions:

- Which rule version was used for a decision?
- Who changed the rule?
- When did the change become active?
- Why did the engine return a particular decision?
- Can we restore the previous version?

For applications that evaluate multiple rules, we also need a clear way to combine their results.

For example, we may use priority order, first-match, or deny-overrides. The choice depends on the business requirement and should be defined explicitly.

## 8. When Does This Approach Fit?

A stateless rule engine works well when:

- Business rules change frequently.
- Rules are mostly condition-based.
- Decisions need to be evaluated quickly.
- Rules need to be managed independently from application releases.
- Decisions need to be traceable and auditable.

It may not be the best choice for complex workflows, event processing, or systems that require forward-chaining rule execution.

Not every application needs a full rule engine. Sometimes normal application code is still the simplest solution.

## Conclusion

A stateless rule engine is a practical way to separate business rules from application code.

Rules can be defined using JSON or an expression language such as CEL. Both formats are converted into a common internal representation and evaluated using a simple stateless function.

This keeps the evaluator small while allowing business rules to change independently, take effect in near real time, and provide clear reasons behind each decision.

The goal is not to build the most powerful rule engine. It is to build one that is simple, predictable, and suitable for the business problems we need to solve.