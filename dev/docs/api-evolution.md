# API Evolution Rules

Async Lib ships as a namespaced unlocked package. Anything a subscriber compiles
against is frozen the moment it ships. These rules exist because breaking them
does not fail our build, it fails the subscriber's **package install**, which is
the worst failure mode available to us: our Apex never runs, so our error
messages never reach them, and they cannot upgrade at all until they edit their
own code.

## The rule

**When you need an implementation from the consumer, use an interface. Never an
abstract member on a shipped class.**

Interfaces can be retired. Abstract members cannot.

- Adding a new interface breaks nobody, because nobody implements it yet.
- Retiring an interface is just "stop checking for it". Subscribers who still
  implement it keep compiling, since implementing an unused interface is
  harmless.
- Adding an abstract member to a shipped global class breaks every existing
  subclass at compile time, so the install fails.
- Removing a global member breaks every subscriber that referenced it, so the
  install fails.

Corollary: enforcement has to live in a **runtime gate**, not in the type
system. The type system cannot be changed after v1, so it cannot be where the
rules live.

## Evidence

All of this was measured on a real unlocked package version installed into a
`--no-namespace` scratch org, not inferred from documentation.

### Removing a global member

`global virtual void resetForRetry()` downgraded to `public`, built, and
installed over an org running the previous version with a subscriber class that
overrode it.

The **build succeeded**. Unlocked packages do not enforce the managed-package
rule at version create time, so nothing stops you shipping this.

The **install failed** and rolled back:

```
Apex compile failure, Details: Apex class SubscriberOverridesReset: line 8, column 26:
@Override specified for non-overriding method: void SubscriberOverridesReset.resetForRetry()
```

### Adding an abstract member

Same mechanism in reverse. A subscriber's existing
`MyChunk extends btcdev.ChunkJob` stops compiling the moment `ChunkJob` gains an
abstract method, so the install fails the same way.

### What interfaces can do

A nested interface in a namespaced package works completely across the boundary:

| Behaviour                                                   | Result                                     |
| ----------------------------------------------------------- | ------------------------------------------ |
| Subscriber writes `implements btcdev.Async.Retryable`       | compiles                                   |
| Package code runs `job instanceof Retryable`                | `true` for implementers, `false` otherwise |
| Package code invokes the subscriber's body with an argument | runs, argument arrives intact              |

### Interface methods must not collide with an inherited virtual

An interface method whose signature **matches** a method the consumer already
inherits is satisfied silently. The consumer writes nothing and it compiles:

```apex
public class DeclaresOnly extends Base implements SameSignature {
} // compiles, no body
```

Give the interface method a signature that cannot be satisfied by an inherited
member, and the compiler enforces it:

```
Class SubIfaceNoBody must implement the method: void btcdev.Async.Retryable.resetForRetry(Integer)
```

## Safe and unsafe changes

| Change                                                |         Safe?         |
| ----------------------------------------------------- | :-------------------: |
| Add a new interface                                   |          yes          |
| Add a `virtual` method with a body to a shipped class |          yes          |
| Add a field to a shipped class                        |          yes          |
| Add an overload                                       |          yes          |
| Stop calling a method we used to call                 |  yes, behaviour only  |
| Add an **abstract** member to a shipped class         | **no, install fails** |
| Remove a global member                                | **no, install fails** |
| Narrow a global member to `public`                    | **no, install fails** |
| Change a global signature                             | **no, install fails** |

`scripts/api-surface.sh` rewrites `public ` to `global ` for the files it lists,
so every `public` member in those files is part of the frozen surface.
`protected` and `private` members are not rewritten and stay free to change.

## `AsyncLibEvent__e`

The event is internal: nothing outside Async Lib publishes or reads it. Its
payload is still a contract, between versions of Async Lib. An event published
by one version can be delivered to the next one after an upgrade, so for each
`Type__c` the JSON in `Payload__c` is add-only. A breaking change gets a new
`Type__c`, and the old handler stays until no event of the old type can be left.
The subscriber never throws: one exception drops every event of the batch, also
those of other transactions.

| `Type__c`             | When it is published                                 |
| --------------------- | ---------------------------------------------------- |
| `SCHEDULE_REGISTERED` | by every `schedule()`, whose caller may do setup DML |
| `SCHEDULE_RAN`        | only when the run cannot save its row directly       |
| `FRAMEWORK_FAILED`    | only when the finalizer cannot save its row directly |

## The schema is part of the API

`AsyncResult__c`, `AsyncResultLink__c` and `AsyncSchedule__c` are read by code
we do not compile: subscriber reports and list views, subscriber Apex, and Apex
Fluently, which reads them with dynamic SOQL because it has no package
dependency on Async Lib. A field name or a picklist value is a string there, so
breaking one fails at runtime in their org, not in our build.

So the schema is add-only, like a global member:

| Change                                                            |         Safe?          |
| ----------------------------------------------------------------- | :--------------------: |
| Add a field, an object or a picklist value                        |          yes           |
| Make a field longer                                               |          yes           |
| Rename or delete a field or an object                             | **no, breaks readers** |
| Rename, delete or deactivate a picklist value we write            | **no, breaks readers** |
| Change what a field or value means, or the units it holds         | **no, breaks readers** |
| Change the JSON shape of `Dependencies__c` other than adding keys | **no, breaks readers** |
| Make a field shorter                                              | **no, breaks writers** |

A new picklist value is only safe because readers expect it: `JobType__c` can
grow, and a type that runs more than one class would leave `ClassName__c` empty.
Say so wherever a reader is told what a field holds.

When a field stops being useful, keep writing it, or stop writing it and say so
in the release notes. Never take it away.

## AsyncCallable

`AsyncCallable` is how code without a compile dependency on Async Lib calls it:
Apex Fluently, other packages, tooling. Its Apex surface is one class and the
one method `System.Callable` fixes, so the real contract is the action names and
the keys going in and out. They follow the add-only rule above.

Adding an action:

1. Add a thin inner class that calls one public `Async` method and nothing else.
   Logic belongs in `Async`, so Apex callers and `AsyncCallable` callers always
   get the same behaviour.
2. Register it in `ACTIONS`. `describe` lists the keys, so callers can check for
   it before calling.
3. Read the arguments through `Arguments.readAs` into a request class, and
   answer with a response class built for the action. Never serialize an
   internal type such as `Async.RequeueSummary`: its shape would quietly become
   part of the contract.
4. Only plain values cross: Id, String, Integer, Boolean, Datetime, and lists,
   sets and maps of them.
5. Throw `IllegalArgumentException` with a `QueueableManager` constant for a
   missing or unreadable argument. Let anything `Async` throws pass through.
6. No permission checks. `Async` has none, and the caller decides who may.
7. Test it in `AsyncCallableTest`, and from outside the namespace in
   `dev/package-tests/consumer-app` through
   `Type.forName('btcdev', 'AsyncCallable')`, the way Apex Fluently calls it.
8. Add it to `website/api/callable.md`.

Never rename or remove an action or a key, and never change a key's type or
meaning. A new input key is optional and defaults to the old behaviour.

Keep the class `global` in source. A managed package cannot see a `public` class
of a source deployment, so `public` would hide it from Apex Fluently in every
org that deployed the source. It is not in `scripts/api-surface.sh` on purpose:
that rewrite would turn its `public` request and response classes `global`.

## When you cannot avoid a breaking change

Prefer a runtime throw at enqueue over anything that blocks the install. It
lands in the caller's transaction, so it surfaces in the consumer's own test run
on a sandbox rather than in production, the upgrade still installs, and the
exception can carry the migration instructions. An install failure can carry
nothing.
