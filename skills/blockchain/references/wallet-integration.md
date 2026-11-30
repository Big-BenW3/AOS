# Wallet Integration

A wallet is a key manager with a browser extension, a mobile app, or a hardware device behind it. Everything your application does with a wallet — connecting, signing, sending — is a conversation with a piece of software the user installed and you do not control, in a page or an app you do not fully control either.

This document covers connecting, state, signing semantics, and the security boundary. Transaction construction from the application's side is in `transaction-design.md`.

**References:** Wallet Standard https://github.com/wallet-standard/wallet-standard · Solana wallet adapter https://solana.com/docs/clients/javascript · Ethereum JSON-RPC https://ethereum.org/developers/docs/apis/json-rpc/

## What a wallet actually is

Three things, and it helps to keep them separate:

| Layer | What it is | What your app can assume |
|---|---|---|
| **The account** | A public key (and, on the EVM, an address derived from it) | Nothing. Possession of an address is not possession of a key. |
| **The signer** | A private key that can produce a signature for that account | Only that a signature exists — and only if you verified it |
| **The session** | The extension's or app's live authorisation for this origin to request signatures | That the user once approved this origin. Not that they are here now. |

A wallet is not a login system, not a user record, and not an identity. See "Address vs identity" below.

## Wallet adapters and discovery

Wallets are discovered at runtime because you cannot know which one the user has.

- **The Wallet Standard** (https://github.com/wallet-standard/wallet-standard) is the cross-chain discovery API. Wallets register themselves and expose a common interface, so you enumerate rather than hardcode. Prefer it over the legacy injected-provider conventions (`window.solana`, `window.ethereum`), which are per-chain, unversioned, and subject to collisions when several wallets are installed.
- **An adapter library** (`@solana/wallet-adapter-react`, or an equivalent for the target chain) wraps discovery, connection state, and the standard event emissions into a hook and a provider. Use one; do not hand-roll the event plumbing.

```tsx
import { WalletProvider, ConnectionProvider } from "@solana/wallet-adapter-react";
import { WalletModalProvider } from "@solana/wallet-adapter-react-ui";
import { PhantomWalletAdapter, SolflareWalletAdapter } from "@solana/wallet-adapter-wallets";

const wallets = [new PhantomWalletAdapter(), new SolflareWalletAdapter()];

export function AppProviders({ children }: { children: React.ReactNode }) {
  return (
    <ConnectionProvider endpoint={rpcEndpoint}>
      <WalletProvider wallets={wallets} autoConnect={false}>
        <WalletModalProvider>{children}</WalletModalProvider>
      </WalletProvider>
    </ConnectionProvider>
  );
}
```

Two rules about the list:

1. **Prefer standard discovery over a hardcoded wallet list.** A list means every new wallet needs a release.
2. **Set `autoConnect` deliberately.** Auto-connect silently restores a session on load. It is convenient and it is also a state your UI must be able to explain — the user did not click anything, and the header now says they are connected.

## Connect/disconnect state

Model the states explicitly, because the wallet emits events you did not ask for.

| State | Cause | What the UI must show |
|---|---|---|
| Disconnected | No wallet authorised | A connect affordance |
| Connecting | User approved in the wallet | A pending indicator, never a success state |
| Connected | Authorised, account available | The address, truncated |
| Account changed | User switched account in the wallet | **Re-derived state** — the previous account's balances and ownership are now wrong |
| Chain changed / disconnected | Wallet switched cluster, or closed | Either re-derive against the new chain, or disconnect cleanly |

The trap: **a connected wallet is not a connected application.** `connect`, `accountsChanged` (`accountChanged` on Solana), `chainChanged`, and `disconnect` are separate events, and a stale UI after any of them is showing the previous user's data. Subscribe to all of them and re-derive what the account means for your application on every emission.

Never derive a cached record keyed only on the address without a re-resolution step. Addresses are reusable across wallets; a keyed record from a previous session must not silently reattach to a new one that happens to use the same address.

## An address is not an identity

> **A wallet address is a public key, not a user.**

Users hold many addresses across many wallets, and they will change them — new device, new wallet app, lost key, deliberate rotation. An application that treats the address as the primary key loses the user the moment they switch, along with everything the old address owned.

Model it correctly: an application user is an entity you own; a wallet is a credential that *references* it, with an explicit link record and an explicit revocation path (`solana.md` §2, "A wallet with an application user profile"). Support more than one wallet per user, and make adding a second wallet the supported path rather than an edge case.

## Signing: messages versus transactions

The two operations look similar in an adapter's API and prove completely different things.

| | Signing a message | Signing a transaction |
|---|---|---|
| What the user sees | Arbitrary bytes (often rendered as text) | A structured summary your dApp/extension decodes |
| What it proves | That the private key for the address produced a signature over these bytes | That the keyholder authorised this specific on-chain action |
| Cost | No fee, no chain interaction | A fee, and (usually) a state change |
| Replay risk | **High** — an unbounded, domain-less signature is a bearer token | Bounded by the transaction's own contents and its blockhash/nonce |

Two rules that follow:

- **A message signature is only meaningful if the message binds a domain, a nonce, and a deadline.** An unbounded `signMessage("hello")` is a credential that can be replayed against any service that accepts a raw signature. Never accept a raw message signature as authentication without a structured, domain-bound payload.
- **Never ask a user to sign a transaction you did not build in full, in a form they can read.** See `transaction-design.md`, "Build a transaction the user can inspect."

On the EVM, EIP-712 typed data gives the user a structured, human-readable signing prompt rather than a hex blob; prefer it. Sign-In with Ethereum is EIP-4361 (https://eips.ethereum.org/EIPS/eip-4361). On Solana the equivalent Sign-In with Solana message is a draft standard, not a finalised EIP — label it as such in your code and check the current specification before relying on its shape.

## Sign-In-With-X for authentication

Sign-In-With-X turns "prove you control this address" into a server-issued session. The mechanism is: the client asks the wallet to sign a structured, domain-bound challenge; the server verifies the signature and issues a session.

The design requirements are the same on every chain:

| Field | Why |
|---|---|
| Domain / URI | Binds the signature to your service, so a signature for your site is not a signature for another |
| Address | The account being authenticated |
| Nonce | Single use; stored server-side; consumed on verification |
| Issued-at and expiration | Bounds the replay window |
| Chain / cluster ID | A testnet signature is not a mainnet signature |
| Statement | What the user is actually agreeing to |

And the rule that makes it real:

> **Verification is server-side, or it is not verification.**

The client produces a signature; it never decides that a signature is valid. A client that verifies and then tells your API "this user is authenticated" has handed the authentication decision to the client — which is the same defect as `RULEBOOK/SECURITY.md` §3.1, wearing a cryptography costume.

```ts
// Server-side: verify the signature, consume the nonce, then issue a session.
import { verifyMessage } from "viem";           // verify against the recovered address, not a claim

async function completeSignIn(body: SignInBody): Promise<Session> {
  const challenge = await challenges.consume(body.nonce);   // single-use; 404 if reused
  if (!challenge) throw new AuthError("Invalid or reused nonce");
  if (challenge.expiresAt < new Date()) throw new AuthError("Challenge expired");

  const message = formatSiweMessage({ ...challenge, address: body.address });

  // The one check that matters: the signature recovers to the claimed address.
  const ok = await verifyMessage({ address: body.address, message, signature: body.signature });
  if (!ok) throw new AuthError("Signature does not match address");

  // Now, and only now, there is a user — the application entity, not the address.
  const user = await users.linkWallet(body.address, { chainId: challenge.chainId });
  return sessions.issue(user.id);                 // opaque, server-side, HttpOnly cookie
}
```

Follow it with the ordinary authentication requirements from `RULEBOOK/SECURITY.md` §6: short-lived access token, a defined refresh path, session invalidation on logout and on wallet removal, and rate limiting on the endpoint. `skills/backend/references/authentication.md` owns the rest.

One more, specific to wallets: **a wallet signature is not an authorization to act on the user's behalf indefinitely.** It authorises one session. Any sensitive operation still needs its own server-side, per-request, per-object authorization check.

## Sending transactions from a wallet

The wallet signs and submits; the application must not assume that either succeeded. The three stages are distinct, and conflating them is the classic bug:

| Stage | What it means | What it does not mean |
|---|---|---|
| **Submission** | The wallet/RPC accepted the signed transaction and returns a signature | That it landed, or that it succeeded |
| **Confirmation** | The cluster has processed and committed it at the requested commitment level | That it is final |
| **Finality** | The commitment level your consequence requires has been reached | Nothing further — but note the level differs per chain |

`sendTransaction` returning a signature is a receipt for an *attempt*. Report success to a user only after the commitment level your consequence requires (`solana.md` §2, "Transaction submission with confirmed execution"). Full detail, including retries and idempotency, is in `transaction-design.md`.

## Popup, extension, and deep-link contexts

How the user's approval UI appears depends on where your code runs, and each context fails differently.

| Context | Behaviour | Failure mode |
|---|---|---|
| **Browser extension popup** | The extension renders its own window; it can be dismissed, closed, or blocked | The user closes the popup mid-approval and your app has no result |
| **In-page (embedded)** | Approval rendered inside the page via the extension's content surface | The page can be spoofed or overlayed; never trust a UI you did not render |
| **Mobile in-app browser** | A webview inside a wallet app, or a browser with a wallet extension that deep-links out | The tab is backgrounded, the app is killed, the deep link returns to the wrong origin |
| **Deep link (mobile wallet app)** | Your app hands off to the wallet app, which signs and redirects back | The redirect scheme is guessable and can be hijacked; the callback can be replayed |

Rules that hold across all of them:

1. **Verify the return, do not trust the redirect.** A deep-link callback is an unauthenticated inbound request. Re-fetch the transaction's confirmation state from the RPC rather than inferring it from the URL parameters.
2. **Bind the callback to the session.** Include a single-use, session-scoped token so a replayed or forged redirect cannot be mistaken for a fresh approval.
3. **Assume the interruption.** The user will background the app, kill the browser, and lose connectivity mid-flow. The application must be able to resume by querying chain state rather than remembering what it was doing.

For mobile wallet flows — in-app browser detection, deep-link scheme registration, wallet-app handoff, and the app-switch lifecycle — pair this document with the platform capability reference for the target platform. The deep-link and app-interruption patterns are platform problems, not blockchain problems.

## Error handling and user cancellation

Classify errors into the states your UI must distinguish, because they need different copy:

| Error | What happened | What to show |
|---|---|---|
| **User rejected** (4001 / `WalletSignTransactionError`-style) | The user declined in the wallet | "Signing cancelled" — retryable, not an error page |
| **No wallet / not installed** | Discovery found nothing | An install prompt with a supported-wallet list |
| **Wrong network** | Wallet is on a different chain or cluster | A switch-network prompt, then re-derive |
| **Insufficient funds** | Cannot cover the amount plus fees | A specific message naming the shortfall |
| **Transaction failed on-chain** | Included and reverted, or an instruction failed | The on-chain reason — never "something went wrong" |
| **Submission failed** | Never reached the cluster | A retry affordance, and nothing reported as done |

Two absolutes:

- **User cancellation is not an error.** Do not log it as one, do not show an error page, and do not retry it automatically.
- **Never swallow an error, and never expose internal detail.** `RULEBOOK/CODE-QUALITY.md` §4.2 and `RULEBOOK/SECURITY.md` §11: the user sees a generic message and a correlation ID; the log has the specifics, scrubbed.

## A wallet connection is an unauthenticated session

> **Until a signature over a server-side challenge has been verified, a connected wallet is an unauthenticated session with a public key attached.**

Everything in the connected state is public. Anyone can read an address. No authority in your application may be granted on the strength of a connection alone — not a profile, not a balance display gated by ownership, and never a write.

Concretely, the sequence is: connect → read-only, public data only → request a domain-bound, nonce-bearing, expiring challenge → wallet signs → **server verifies and consumes the nonce** → session issued → server-side authorization per request, per object, from there on.

## Failure modes

- **Treating the address as the user.** The user changes wallets and takes their identity with them.
- **Caching state on connect and not invalidating on `accountsChanged`.** The UI shows the previous user's balances.
- **Accepting a client-asserted "authenticated" flag** instead of verifying the signature server-side.
- **A nonce-less or domain-less challenge.** A replayable bearer credential.
- **A raw `signMessage` used as a session token.** Replayable against any service that accepts a raw signature.
- **Reporting success on submission.** The signature is a receipt for an attempt, not a result.
- **Trusting a deep-link callback.** An unauthenticated inbound request; re-fetch the confirmation state.
- **Treating user cancellation as a system error.** Wrong copy, wrong telemetry, wrong retry behaviour.
- **An in-page approval UI trusted as authentic.** You did not render it.
- **Auto-connect with no state machine.** A header that says "connected" for a session the user never started.