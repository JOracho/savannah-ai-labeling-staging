# Savannah AI Labeling — Worker Payment Operations

**Environment:** Staging operating procedure  
**Version:** 1.0  
**Date:** 15 December 2026  
**Owner:** Savannah administration and finance

This procedure supports the public Worker Standards & Payment Policy. It is an operational checklist, not a substitute for Kenyan employment advice or an individual worker agreement.

## Non-negotiable controls

1. Do not release a production, pilot or mandatory project-training batch until client funding is confirmed and worker compensation is allocated.
2. Do not ask workers to pay recruitment, activation, placement or project-access fees.
3. Do not use mandatory project training or a productive pilot to obtain unpaid deliverables.
4. Do not invite a worker into an external annotation workspace until a funded batch exists and the worker has accepted the written batch terms.
5. Do not mark a payment as paid without the payment date and bank/mobile-money transaction reference.
6. Client payment delays do not cancel Savannah's payment commitment to the worker.
7. Do not promise ongoing work unless a funded project and capacity plan exist.

## A. Before assigning a worker

- [ ] Client agreement, purchase order or written project authorization is in place.
- [ ] Project scope, volume, delivery dates and acceptance criteria are documented.
- [ ] Worker classification and engagement terms have been reviewed.
- [ ] Worker rate, unit of measurement, currency and payment date are approved.
- [ ] Training, pilot, transport, data and other allowances are budgeted where applicable.
- [ ] Client funds cleared for the worker batch are recorded.
- [ ] Confirmed funds cover at least the worker batch's estimated compensation and allowances.
- [ ] Reviewer and project-management costs are budgeted separately.
- [ ] A payroll reserve is available; do not use the same funds for unrelated expenses.

## B. Create and open the funded batch

1. Create the project assignment in the admin portal.
2. Open **Funded batches & worker payments**.
3. Select the worker's assignment.
4. Enter a unique batch code and choose Production, Paid pilot / calibration, or Mandatory project training.
5. Describe the scope, deliverable and acceptance criteria.
6. Enter assigned units, unit label, positive rate per unit, transport/data allowances and target review date.
7. Enter the worker payment due date.
8. Enter the internal client funding reference and confirmed funding amount.
9. Submit **Confirm funding and open worker batch**.
10. Confirm the batch appears as open and funded in the admin list.

Only one active or submitted batch may exist for an assignment at a time. Complete review before opening another batch. For milestone payments, split the work into separately funded batches; each batch currently produces one payment statement.

The database will reject an attempt to open a batch without a funding record, a positive worker rate and a worker payment due date. Confirmed funding must cover the worker batch's calculated compensation and allowances. Funding evidence is admin-only and immutable after recording. Once a worker accepts batch terms, the rate, scope, allowances and due date cannot be silently changed; create a new batch and obtain fresh acceptance for any change.

## C. Worker terms acceptance and external tool access

1. Ask the worker to sign in to the annotator portal.
2. The worker reviews the batch code, type, scope, units, rate, allowances, review target and payment due date.
3. The worker selects **Accept assignment & batch terms** or the corresponding acceptance action.
4. The portal stores a timestamped snapshot of the terms accepted.
5. Only after acceptance, send the worker an individual invitation to CVAT, Supervisely or the client's BYOT platform.
6. Record the external invitation status in **Track individual workspace invitations**.
7. Never share passwords or reuse another worker's external account.

## D. Training and pilot work

- Mandatory project training is recorded as a Training batch and paid at the agreed rate.
- Client-requested calibration or qualification work is recorded as a Paid pilot batch.
- Define the number of units or hours and the acceptance criteria before the activity.
- Do not ask workers to produce usable client output as an unpaid "test".
- If the client expands the training or pilot scope, obtain written approval and update compensation before the additional work begins.

## E. Review and payment statement

1. The worker submits the batch through the assigned workflow.
2. The reviewer checks the work against the agreed rubric and records the result.
3. Corrected work, rejected units and rework units must be supported by specific feedback.
4. When the assignment is marked approved, the batch becomes eligible for a payment statement.
5. In **Create payment statement after QA approval**, select the approved batch.
6. Enter accepted, rejected and rework units. These quantities must not exceed the assigned units.
7. Enter allowances and any lawful, contractually agreed deductions.
8. Set the expected payment date and a worker-facing explanation.
9. Select **Approve and issue payment statement**.
10. Verify the statement appears in the worker's dashboard with gross, allowances, deductions and net amount.

Approved financial amounts, due dates and worker-facing terms are locked in the database. Payment status can progress from approved to processing to paid, but cannot be reset to draft or silently reversed. If a correction is required, do not edit the approved record; document the reason and approval in the finance ledger and issue a separately documented supplemental or corrective record. The portal does not yet automate that adjustment workflow.

## F. Make and record payment

1. Pay the worker through the agreed bank or mobile-money channel.
2. Confirm the transfer has actually succeeded.
3. Select the payment statement in **Record payment and transaction reference**.
4. Enter the exact transaction reference.
5. Select **Mark payment as paid**.
6. Confirm the paid date, reference and status appear in the admin record and the worker's statement.
7. Reconcile the payment register against the bank/mobile-money statement.

The portal records payment status; it does **not** initiate bank or mobile-money transfers. Finance must make the transfer through the approved payment channel before marking it paid.

## G. Payment queries and disputes

- The worker submits the query from the payment statement.
- Acknowledge within two business days.
- Review the accepted units, rate, allowance, deduction and transaction evidence.
- Pay any undisputed amount when due.
- Record the explanation and select In review, Resolved or Rejected.
- Aim to provide a decision or progress update within ten business days.
- Do not retaliate against a worker for raising a good-faith query.
- Keep the issue and resolution in the portal record.

## H. Cancellation, pause and onsite/remote support

- Notify affected workers promptly when a project is paused or cancelled.
- Reconcile and pay completed work up to the stop point.
- Apply any agreed cancellation payment for reserved time, scheduled attendance or committed training as written in the work order.
- Record the calculation and approval in the finance note and payment statement.
- Before onsite attendance, confirm location, schedule, safety arrangements and any agreed transport, meals or accommodation.
- Before remote work, confirm equipment requirements, data/internet allowance and outage reporting procedure.
- Consider documented connectivity, power or platform outages fairly.

## I. Weekly finance and worker-experience checks

- [ ] Compare open batches against cleared client funding.
- [ ] Confirm worker reserve covers all approved and upcoming payment obligations.
- [ ] Review payments due in the next seven days.
- [ ] Investigate overdue or disputed payments immediately.
- [ ] Reconcile all payments marked paid against transaction references.
- [ ] Review batches awaiting QA longer than the stated review window.
- [ ] Check that no external invitation was marked sent before batch acceptance.
- [ ] Collect worker feedback and identify recurring quality, tooling or communication issues.
- [ ] Keep confidential client funding evidence restricted to authorized administrators.

## Portal limitations to keep in mind

- Payment transfers are manual; the portal does not connect to a bank or mobile-money provider.
- The portal records batch terms, acceptance, statements, disputes and payment references.
- Automated email/SMS notifications for payment events have not yet been verified. Until they are implemented and tested, the project manager must notify workers through the agreed communication channel and retain a record.
- Cancellation payments, transport reimbursements and any special engagement terms must be documented in the work order and finance notes.
- The policy and engagement templates require review by a Kenyan employment-law professional before use at scale.
