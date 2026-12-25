# Account

Getting in and out: the welcome pages on first launch, signing in and out, and deleting the account from inside the app.

## Sub-features

- `account-onboarding` first launch shows a welcome page (`onboarding.continue`), then a page with `onboarding.signIn` and `onboarding.onDevice` ("Use local models only"). Either one opens the chat.
- `account-card` the card at the top of Settings. Signed out: `Sign in with AnyRouter` and `Create account`. Signed in: the row `account.row`, which opens the account page (`account.page`): credits, free requests, plan, links (US storefront), Sign Out, Delete Account.
- `account-sign-out` the page's `Sign Out` (`account.sign-out`) brings the sign-in prompt back.
- `account-delete` the page's `Delete Account` (`account.delete`) asks in a confirmation dialog (`account.delete.confirm`), deletes, then signs out. Failure shows the alert "Couldn't Delete Account".

## How to get to it (user POV)

- Onboarding: a first launch with no saved choice.
- Settings tab, top card, then the account page.

## Driving it with the journeys harness

Preconditions:

- Demo launch, signed in. Signed out: `-ARDemoSignedOut YES`. Onboarding: `-ARDemoOnboarding YES`.

- **Delete.** `openSettings`. `account.row` exists. Tap it, tap `account.delete`, tap the dialog's `Delete Account` button. `Sign in with AnyRouter` shows and `account.row` is gone.
- **Sign in and out.** Flow `AccountCardTests`: signed out, tap `Sign in with AnyRouter`; the account row appears; `Sign Out` on its page brings the prompt back.
- **Onboarding.** Flow `OnboardingTests`: `onboarding.continue`, then `onboarding.onDevice` or `onboarding.signIn`; `composer.input` exists and the welcome page is gone.
- **Proof.** Journey `account` (light and dark): `account-signed-in`, `account-page`, `delete-confirmation`, `signed-out-after-delete`, with an audit on the first and last. Flows give result lines only. First run: 48938840579, passed on iPhone 17 Pro, both passes, 8 screenshots read.

## Gotchas

- The confirmation is a popover anchored to the Delete Account row, with the message and one `Delete Account` button.
- Demo sign-in, sign-out and deletion are fakes. Clerk, the minted device key and `DELETE /api/v1/me` are not exercised. Say so.
- "Delete Account" is the label of both the row and the dialog button. The journey separates them by id. If the dialog button hides its id, it falls back to the label.
- Deleting does not clear chats or models on the device. The dialog says so.
- A real account deletion on a device whose key has no Clerk session behind it asks the user to sign out and in again. Demo data cannot show that.
