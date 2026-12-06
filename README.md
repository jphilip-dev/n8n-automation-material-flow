# MaterialFlow – Warehouse & Materials Management Automation

An internal warehouse and materials management automation system designed to handle material receiving and issuance requests, inventory updates, and manager approval workflows for a manufacturing company.

Built with **n8n, PostgreSQL, Redis, and JavaScript**, MaterialFlow automates inventory-related transactions and approval processes while maintaining transaction records and inventory consistency.

## Features

- **Material Receiving & Issuance** – Submit material receiving and issuance transactions through a custom web interface.
- **Inventory Management** – Automatically update material stock based on transaction type and approval decisions.
- **Manager Approval Workflow** – Managers receive email notifications with separate approval and rejection links.
- **Secure Approval Tokens** – Random hexadecimal tokens are hashed using SHA-256, expire after 24 hours, and can only be used once.
- **Employee Verification** – Validate employee ID and PIN when submitting transactions. PINs are stored using bcrypt hashing.
- **Email Notifications** – Notify managers of new transactions and workers of the final resolution.
- **File Attachments** – Support up to 5 image or PDF attachments per submission, with a 5 MB per-file limit and 10 MB combined limit.
- **Redis Caching** – Cache the materials list for 10 seconds to reduce repeated database queries.

## Technology Stack

| Technology | Purpose |
|---|---|
| n8n | Backend workflow automation and API endpoints |
| PostgreSQL / Supabase | Database and transaction management |
| Redis | Materials list caching |
| JavaScript | Frontend interactions and workflow data processing |
| HTML & CSS | Custom transaction interface |
| Gmail | Manager approval requests and worker notifications |

## Workflow Architecture

MaterialFlow uses four main webhook endpoints.

### 1. Frontend Form – GET

Serves the custom HTML, CSS, and JavaScript frontend directly through n8n.

The frontend provides:

- Receiving transaction form
- Issuance transaction form
- Dynamic materials selection
- Optional file attachments
- Form validation and submission
- Success modal displaying the generated transaction number

### 2. Materials API – GET

`https://automationabc.com/webhook/material-flow/api/materials`

Retrieves the available materials list from PostgreSQL.

The workflow first checks Redis for a cached materials list. If the cache is unavailable or expired, it queries PostgreSQL and stores the result in Redis with a 10-second TTL.

The response contains material information such as IDs, names, codes, and units, without exposing current stock quantities.

### 3. Transaction Submission API – POST

`https://automationabc.com/webhook/material-flow/api/transactions`

Processes receiving and issuance submissions.

Main operations:

1. Parse the incoming request, including multipart form data and attachments.
2. Validate required fields and employee credentials.
3. Validate the requested materials and quantities.
4. Create the transaction and associated transaction items.
5. Generate separate approval and rejection tokens.
6. Store the hashed tokens in PostgreSQL.
7. Send the manager an email containing transaction details, materials, quantities, and optional attachments.

The endpoint returns formatted success or error responses that the frontend uses to display the appropriate result.

### 4. Transaction Resolution API – GET

`https://automationabc.com/webhook/material-flow/api/approval`

Processes manager approval and rejection decisions through email links.

Main operations:

1. Validate the submitted token.
2. Verify that the token exists, has not expired, and has not been used.
3. Confirm that the transaction is still pending.
4. Process the approval or rejection decision.
5. Update inventory accordingly.
6. Record the manager's decision and token usage.
7. Notify the submitting employee through email.
8. Display a success or error response to the manager.

The decision is processed immediately when a valid approval or rejection link is opened.

## Inventory Processing Logic

MaterialFlow handles receiving and issuance differently to maintain inventory consistency.

| Transaction | Submission | Approval | Rejection |
|---|---|---|---|
| Receiving | Transaction created as pending | Stock increases | No stock change |
| Issuance | Stock deducted/reserved | Deduction remains | Stock restored |

This approach reserves inventory during pending issuance requests and prevents rejected requests from permanently affecting stock quantities.

## Approval Token Security

Each transaction receives two separate tokens:

- Approval token
- Rejection token

Tokens are generated as 32-character hexadecimal strings. Only their SHA-256 hashes are stored in PostgreSQL using `pgcrypto`.

Additional validation includes:

- 24-hour token expiration
- Token usage tracking through `used_at`
- Transaction pending-status validation
- Prevention of reused or expired approval links

## Database Structure

The PostgreSQL database uses the `n8n_project_material_flow` schema.

| Table | Description |
|---|---|
| `employees` | Employee information, roles, departments, and hashed PINs |
| `materials` | Material catalog and current inventory quantities |
| `transactions` | Receiving and issuance transaction records |
| `transaction_items` | Materials and quantities associated with transactions |
| `approval_tokens` | Hashed approval and rejection tokens |

Additional database functionality includes:

- Custom PostgreSQL ENUM types
- Automatic transaction number generation (`RCV` / `ISS`)
- Automatic material code generation (`MAT-xxxxx`)
- Automatic `updated_at` triggers
- Database constraints for inventory quantities and transaction decisions
- `pgcrypto` for PIN and token hashing

The complete database schema is available in [`database/material_flow.sql`](database/material_flow.sql).

## Screenshots

### Transaction Interface

**Receiving**

<img src="screenshots/fullpage_receiving.jpeg" alt="MaterialFlow Receiving Interface" width="700">

**Issuance**

<img src="screenshots/fullpage_issuance.jpeg" alt="MaterialFlow Issuance Interface" width="700">

### n8n Workflow Architecture

**Frontend and Materials API**

<img src="screenshots/workflow_frontend_and_materials_hook.png" alt="Frontend and Materials Workflow" width="800">

**Transaction Submission**

<img src="screenshots/workflow_form_submission_hook.png" alt="Transaction Submission Workflow" width="800">

**Approval and Resolution**

<img src="screenshots/workflow_approval_hook.png" alt="Approval Workflow" width="800">

### Email Notifications

**Manager Transaction Request**

<img src="screenshots/transaction_request_email.png" alt="Manager Transaction Request Email" width="600">

**Worker Resolution Notification**

<img src="screenshots/resolution_worker_email.png" alt="Worker Resolution Email" width="600">

### Manager Resolution Responses

**Successful Resolution**

<img src="screenshots/transaction_resolution_success_page.png" alt="Successful Transaction Resolution" width="600">

**Failed Resolution**

<img src="screenshots/transaction_resolution_error_page.png" alt="Failed Transaction Resolution" width="600">

## Repository Structure

```text
n8n-automation-material-flow/
├── README.md
├── database/
│   └── material_flow.sql
├── screenshots/
│   ├── fullpage_issuance.jpeg
│   ├── fullpage_receiving.jpeg
│   ├── resolution_worker_email.png
│   ├── transaction_request_email.png
│   ├── transaction_resolution_error_page.png
│   ├── transaction_resolution_success_page.png
│   ├── workflow_approval_hook.png
│   ├── workflow_form_submission_hook.png
│   └── workflow_frontend_and_materials_hook.png
└── workflows/
    └── Material Flow Automation.json
```

## Project Scope & Limitations

- Employee authentication uses per-transaction ID and PIN verification rather than a traditional login and session-management system.
- Employee registration and PIN reset functionality are outside the project's scope.
- The frontend focuses on receiving and issuance submissions; it does not include a separate inventory dashboard.
- Manager approval routing currently uses a configured warehouse manager.
- Attachments are forwarded directly through Gmail and are not permanently stored.
- Redis is used exclusively for materials-list caching.

**Deployment Note:** The application is self-hosted. The public webhook URLs depend on the host machine, n8n instance, and Cloudflare Tunnel being online. Consequently, the endpoints are not guaranteed to be available 24/7.

---

**Note:** This is a portfolio project demonstrating workflow automation, database design, inventory processing, and approval automation using n8n and PostgreSQL.