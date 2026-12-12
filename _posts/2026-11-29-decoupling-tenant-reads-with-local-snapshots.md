---
layout: post
title: "Decoupling Tenant Reads with Local Snapshots"
description: "Local tenant snapshots for faster reads, stronger isolation, and lower central dependency."
tags: ["software-engineering", "system-design", "multi-tenancy", "local-first", "aws-s3"]
---

In many multi-tenant systems, every read passes through a central service for tenant-specific records, configuration, or routing decisions. This adds network latency and couples read availability to the central database and API.

A local snapshot can remove that dependency. The system publishes an isolated, encrypted snapshot for each tenant; tenant workloads download it, verify it, and evaluate reads from memory.

Availability improves only after a workload downloads a valid snapshot and key material; boot, key access, and revocation still depend on the control plane.

For example, when Tenant A updates a record, the database commits the write and the compiler publishes snapshot v1042. Tenant A's workload verifies, decrypts, and atomically swaps v1042 into RAM. Subsequent reads run locally even during central API outages.

## Architecture

![Decoupling Multi-Tenant Read Availability Architecture](/assets/images/decoupling-tenant-reads-with-local-snapshots/decoupling-tenant-reads-architecture.svg)

Writes land in the primary database, where an outbox or CDC pipeline streams committed changes to a snapshot compiler. The compiler uploads the immutable snapshot payload first and publishes the signed manifest last. Outbox patterns preserve write-and-event ordering inside a single database transaction, while log-based CDC requires explicit offset and retention management.

The tenant workload:

1. Polls a lightweight manifest.
2. Downloads the snapshot with tenant-scoped authorization.
3. Verifies its signature and integrity.
4. Atomically replaces the last known-good in-memory state.

The runtime does not need to poll a binary snapshot when the manifest is unchanged. ETag or version checks should be rate-limited and retried with jitter.

When a CDN sits in front of S3, the manifest should use `Cache-Control: no-cache, must-revalidate`. This forces the edge node to revalidate the ETag with S3 instead of serving an old manifest. An unchanged manifest then returns `304 Not Modified` with no snapshot payload.

## Manifest Contract

A manifest identifies exactly what the workload should install:

```json
{
  "tenant_scope": "8f3b2a91c7a8...",
  "snapshot_version": 1042,
  "database_watermark": "0/16B6C50",
  "schema_version": "3.2",
  "snapshot_path": "snapshots/v1042.bin.enc",
  "sha256": "9f86d081884c...",
  "signature": "base64-ed25519-signature"
}
```

Before installing the snapshot, the workload verifies the signature, tenant scope, schema compatibility, snapshot version, and SHA-256 checksum.

The signature proves origin and prevents an unsigned manifest from being accepted. SHA-256 catches payload corruption but does not prove origin. Workloads track the latest installed `snapshot_version` to reject replayed or older manifests. Key rotations and revocation use authenticated control-plane updates, not fields in the snapshot manifest.

## Isolation and Encryption

Tenant IDs should not appear directly in logs or object paths. A deterministic keyed hash, such as HMAC-SHA-256, can reduce identity correlation:

$$\text{S3 Path} = \text{HMAC-SHA256}(\text{system\_salt},\ \text{tenant\_id})$$

This is a data-minimization measure, not authorization. The control plane must authenticate the tenant and issue credentials limited to that tenant's manifest and snapshot objects.

Store snapshots in an envelope:

* AES-256-GCM encrypts the snapshot with a tenant-specific Data Encryption Key (DEK).
* A Key Encryption Key (KEK) wraps the DEK.
* KMS manages the KEK.
* The ciphertext includes a unique nonce and additional authenticated data for the tenant scope and snapshot version.

Changing a path hash salt or rotating encryption keys requires a bounded overlap period. Existing objects and workloads must not be invalidated unexpectedly.

## Consistency and Failure Handling

The snapshot compiler should publish a stable application sequence or tenant entity version, rather than relying only on wall-clock time. A database LSN can trace cluster position, but it does not by itself define a tenant-consistent application snapshot.

Publishing order must be:

1. Capture a transactionally consistent tenant view.
2. Compile and encrypt the snapshot.
3. Upload and verify the immutable object.
4. Publish the signed manifest last.

Deletes must be represented in the snapshot by the same application sequence. Use tombstones or a complete tenant-state projection rather than deleting the source record without a corresponding snapshot change.

| Failure | Behavior |
| --- | --- |
| Compiler unavailable | Keep the active snapshot and report snapshot lag |
| S3 or CDN unavailable | Keep serving while cache policy permits |
| KMS unavailable on cold boot | Refuse reads until key access recovers |
| Invalid manifest or snapshot | Reject the artifact and keep the last known-good state |
| Snapshot too old | Fail closed for authoritative authorization or entitlement reads; apply a separate stale-read policy for less critical data |
| Tenant revoked | Evict the workload or remove local snapshots when required |

A successful write is only visible after the next snapshot publication. Choose and document an acceptable staleness budget. Expose the active snapshot version and database watermark in health checks and diagnostics.

Read behavior should differ by data type. Authorization and entitlement decisions should stop or require a central fallback after their freshness deadline. Routing records or reports may allow a documented stale fallback.

## Offline Reads and Revocation

Nodes with a valid cached snapshot can serve reads after the central database and API become unavailable. Their clock, cache age, and key handling still need to be protected.

There are two cold-start choices:

* **Require key service:** cache the wrapped DEK and require KMS or a local key provider to unwrap it during cold boot.
* **Strictly offline:** cache the plaintext DEK in a hardware-backed or platform-protected key store, allowing cold boot only if that key store is available.

The plaintext DEK is more convenient offline but has a higher security risk if the node is compromised.

Revocation cannot instantly erase process memory or a disk on an unreachable node. The control plane should deliver a signed revocation epoch over an out-of-band channel, such as a control stream or signed system configuration. Use a bounded server-clock lease or monotonic lease instead of trusting only the node's wall clock. Pod eviction or credential invalidation is required when revocation must be immediate.

An unseeded pod on a new ephemeral node has neither an in-memory snapshot nor a local disk copy. Container images can optionally include a signed, tenant-neutral baseline containing static application schemas or an empty state projection. It can satisfy startup readiness without serving tenant data and is only a temporary fallback. It must be replaced or removed once an authenticated tenant snapshot is available.

## Trade-Offs

**Benefits**

* Removes central database calls from the steady-state read path.
* Reduces accidental shared-memory exposure for tenant-dedicated workloads.
* Limits snapshot corruption to the affected tenant's artifact.

**Costs**

* Writes can cause one snapshot per tenant.
* Read-after-write consistency becomes eventual.
* Storage, keys, lifecycle rules, polling, and stale-data behavior add operational state.
* Shared edge gateways can become expensive if every tenant is polled independently.

For shared infrastructure, centralize synchronization in a bounded worker pool and distribute snapshots to tenants or workload shards. Fixed 15-second polling loops need jitter and exponential backoff. Monitor snapshot lag, download failures, cache age, decryption failures, KMS latency, out-of-order publications, and revocation propagation.

## When It Fits

Use this pattern when reads dominate, tenants have partitionable data, snapshot staleness is acceptable, and tenant-dedicated or strongly bounded workloads are practical.

Avoid it for rapid read-after-write requirements, datasets that exceed node memory, shared proxies with many transient tenants, or systems that require immediate global revocation.

The benefit is local read availability, not transactional consistency or immediate revocation. Snapshot publication, encryption, cache expiry, and stale-data handling determine whether the design is reliable in production.
