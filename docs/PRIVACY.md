# Employee privacy and incident runbook

This is an implementation checklist for one employer in Maharashtra. Real processing, response ownership and retention periods need employer approval and legal review. The public screen displays a draft until configured. A case records work to be done. Closing it does not change payroll, erase files, contact anyone or prove compliance.

## Before using employee data

- [ ] Appoint an accountable privacy contact and a deputy. Authorize trained reviewers with **Privacy.Manage** and All scope. Only SuperAdmin receives the initial grant. Another officer must decide a reviewer’s personal requests.
- [ ] Publish accessible notice text, contact details and an alternative channel for leavers and anyone who cannot sign in. Include the employer’s identity, data categories, purposes, recipients, rights, grievance procedure, languages and how to approach the Board. Archive each approved version outside the application.
- [ ] Configure `Privacy:Version` (up to 80 characters), `Privacy:Notice`, `Privacy:Contact` and `Privacy:ResponseDays`. Increment the version whenever text or purpose changes. Use an approved response target within 1–90 days. Without a target the application leaves the due date blank. Have an officer check the queue each day. Rule 14 sets a 90-day ceiling for the published grievance period when applicable. [DPDP Rules, rule 14](https://www.meity.gov.in/static/uploads/2025/11/53450e6e5dc0bfa85ebd78686cadad39.pdf?v=20261027115856#page=30)
- [ ] Establish the lawful basis for each activity. Assess employment uses under [DPDP Act, section 7(i)](https://www.meity.gov.in/static/uploads/2024/02/Digital-Personal-Data-Protection-Act-2023.pdf#page=7). Keep optional purposes separate. Configure `Privacy:OptionalPurpose` only for a single approved optional use (up to 250 characters). Review withdrawal records before any optional processing. No automated downstream consent enforcement is connected.
- [ ] Record processors, subcontractors, access locations and transfers. Confirm contractual safeguards, deletion assistance and incident escalation for hosting, backups, mail and payroll providers. Review any child data or special designation separately.
- [ ] Validate the phased commencement schedule with counsel before launch. The [commencement notification](https://www.meity.gov.in/static/uploads/2025/11/c56ceae6c383460ca69577428d36828b.pdf#page=2) places many operational provisions in the 18-month group. Recheck amendments and other employment, tax, security and records obligations.

## Data and retention register

| Record group | Purpose and storage | Owner review |
|---|---|---|
| Workforce | Directory, history, statutory and bank records in SQL | HR verifies access, last-four Aadhaar handling, encryption and key recovery |
| Documents | Encrypted local files and SQL metadata | HR checks redaction, retired versions and any separate signed originals |
| Attendance | Punches, absence and leave ledger | HR reconciles source files, approved corrections and locked months |
| Payroll | Declarations, results, statements and exported files | Payroll and finance review statutory duties, disputes and restricted downloads |
| Security | Account factors, refresh hashes, audit, mail queue and telemetry | IT checks retention, encryption, access, incident evidence and backup rotation |
| Privacy | Case category, subject account, policy version, decision and timestamps | Privacy officer retains supporting evidence separately under the case ID |

1. Define each group's trigger, approved retention period, legal basis, owner, location, backup expiry and review date. Check applicable minimum preservation duties including [rules 6 and 8](https://www.meity.gov.in/static/uploads/2025/11/53450e6e5dc0bfa85ebd78686cadad39.pdf?v=20261027115856#page=26). Do not use a single blanket period.
2. In **Privacy queue**, register a Retention review with the approved date. Link its ID to the restricted register containing the exact records. Use **Hold** on relevant erasure and retention cases during disputes, inquiries and statutory holds. Holds block completion of the individual case. Propagate them to every affected store and processor manually.
3. Record the release authority before moving a hold back to Review. Confirm scope, date, any outstanding holds and lawful retention. Require a separate approved disposal operation. Preserve immutable payroll history. Reconcile backups and processor confirmations, log the result and schedule the next review. No automatic deletion or recurring scheduler is enabled.

## Employee requests

1. Open **My privacy requests** or use the designated alternate channel. Keep documents, identifiers and allegations out of logs. Employees receive a case number. Use a verified channel for evidence, nominee details and responses. The officer queue shows account IDs.
2. Review the case and verify identity and any representative’s authority. For access, prepare a scoped summary and applicable disclosures. Correct inaccurate data using the authorized source workflow. For erasure, check linked records and holds first. Verify nominations separately. Investigate grievances and explain escalation. A notice acknowledgement and an optional consent are distinct records.
3. On withdrawal, identify the relevant purpose and previous versions, stop the optional use and notify processors. Record evidence. For older purposes use the case ID and verified channel to clarify the scope.
4. Give the employee the decision, reasons and available escalation routes securely. Record completion or decline. Check deadlines independently of application availability. Pending cases and decisions are retained with audit events.

## Incident response

Start the incident procedure immediately. Record awareness time in UTC, classification, affected systems, categories and incident lead in a restricted incident file. Register an Incident in **Privacy queue**. Contain the exposure, preserve evidence, revoke affected access and identify individuals and processors. Do not attach raw records to the case.

When applicable, notify affected people and the Board without delay. Give people a clear account of the event, likely effects, mitigations, protective steps and a contact. Send the Board the initial assessment and the required follow-up within 72 hours of awareness unless an extension is allowed. Track delivery, impact, cause, corrective actions and lessons. [DPDP Rules, rule 7](https://www.meity.gov.in/static/uploads/2025/11/53450e6e5dc0bfa85ebd78686cadad39.pdf?v=20261027115856#page=26)

The incident lead must check other applicable reporting deadlines immediately. The case date is a review prompt. It does not send notifications or track the statutory clock. Rehearse with synthetic data, test restoration and confirm officer coverage before production.
