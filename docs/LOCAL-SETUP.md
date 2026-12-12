# Tailor Express POS — standalone Flutter web app

This is a regular, self-hosted web app. Staff sign in using their Tailor Express username and password. It runs independently of ChatGPT, OpenAI, Cloudflare Workers and D1. Nothing is uploaded automatically.

## Check it locally

1. Install Node.js 22.13 or newer.
2. If using a source checkout, run `npm ci --omit=dev` first; the standalone ZIP includes runtime dependencies. First time only: run `Setup-Admin.cmd` to provision the initial administrator. This local command asks for your name, username and a hidden password. It preserves an existing administrator.
3. Double-click `Start-POS.cmd`, or run `npm start` from the app folder.
4. Visit **http://localhost:3000** and sign in. There is no public registration or browser-based initial-account creation.
5. In **Administration**, use **Add branch** to create a branch with a unique name and invoice code. Admin creates Supervisor, Manager, Reception and Tailor accounts, sets their passwords, and checks all their allowed branches.

Only Admin can create or change staff accounts. The initial local setup command (or private administrator environment variables on the server) exists solely to provision the first Admin. There is no preset password.

### Role dashboards and branch access

- **Admin:** overview of all branches, financial totals, unassigned work, tailor tracking, catalogue management and user administration.
- **Supervisor:** combined dashboard and tailor tracking across assigned branches, plus invoices, payments, reports, financial overrides, assignments and progress corrections for those branches. Only Admin can create branches, manage accounts or edit catalogue prices. Adding or removing a Supervisor's branch access takes effect on the next server request.
- **Branch Manager:** branch dashboard, invoices, payments, reports, tailor assignments and progress corrections for assigned branches. Managers can apply financial overrides; only Admin manages user accounts and catalogue prices.
- **Reception:** the familiar POS and branch dashboard, customer invoices, payments and receipts. Staff can view and assign invoices only within their assigned branch access.
- **Tailor:** their own workload dashboard and tracking page. They can read garment instructions and authorized documents for assigned services, add notes, and move work through Pending, In Progress, On Hold and Awaiting Review. Reception checks finished services before they become Completed. Tailors cannot view invoice prices, payments, other tailors' services, the POS, or user administration.

Existing Cashier accounts are treated as Reception without deleting or replacing the accounts. Existing Branch Manager accounts retain their branch and financial permissions. Existing email logins continue to work; Admin can add usernames to these accounts without replacing them. New accounts use usernames (3?50 letters, numbers, dots, hyphens or underscores) and passwords.

Branches are stored in the database, so creating one requires no code change or rebuild. Aventura is active again in location selection and staff assignments under its existing AV code. Its historical invoices, payments and documents are preserved. Assign the branch to the relevant staff and map it to the matching inventory branch for delivery.

Home Service is available under its existing branch ID `home` and invoice code `HS`. The startup migration adds it if missing or reactivates it on existing installations. Admin assigns Home Service to the staff who should access it; creating or activating the branch does not give other staff access. Customer-home delivery requests still use the original invoice's branch.

### Customers and service instructions

Click **Walk-in customer** in the POS to search by name or phone, open a saved profile, edit contact details, view the selected branch's invoice history, or add a customer. Click **Select customer** to attach the saved customer to the invoice. Updating a profile does not rewrite previously issued invoices.

Choosing a service adds it straight to the Item Name list. Click that added service in the cart to enter or edit its garment notes or measurements, quantity and permitted price. Selecting from the catalogue does not open the notes dialog. The same service with different notes stays on separate invoice lines, and those instructions are included in tailor tracking and the invoice PDFs.

In **Order Notes**, click **Collection date** to choose from a calendar; the clear button removes the optional date. Item, sales and tracking searches have a clear button to restore the list. Customer phone fields use a phone keypad on supported devices. In shared entry dialogs, tapping a numeric value selects it for replacement, and the keyboard's Next/Done buttons move through fields without saving the form. Multiline notes keep their line breaks; use Save to confirm changes.

### Printing, assignment and manual WhatsApp

Selecting a **Home Service fee** item in any branch opens the booking app's active area prices. Select the customer area and choose **Add fee to invoice**. The fee appears beside the services in the cart; click its row to change the area or use its remove button. POS fetches current prices from `https://tailor-express-booking.onrender.com/api/area-prices` and validates the selected fee again when saving. Most areas cost 5 or 7 KWD; any other active booking rate, including 10 KWD, is honored. Saved invoices keep their original fee and area. This fee is excluded from service discounts and tailor work credit, persists with held invoices and appears in receipts and WhatsApp PDFs. It does not create a booking or delivery request. Ordinary delivery remains separately priced by inventory and requires its existing dispatch approval. No extra Render setting is needed for the current booking app; `HOME_SERVICE_BOOKING_URL` optionally changes its origin. If booking prices are unavailable or changed, staff must retry or review the new quote before saving an invoice with this fee.

To include home delivery before the first print, choose **Pay & Print → Add home delivery**, enter the delivery area, recipient phone and address, then **Add delivery to invoice**. Its fee is part of the same invoice and prints with the services. In the cart, Delivery fee appears directly below the services with quantity 1, price and amount; click the row to edit the delivery details. The displayed subtotal includes this fee, which is charged once. A delivery draft stays local until Reception or Admin has checked the work, then Reception, Admin or a Supervisor assigned to that branch approves **Sales List → View sale → Customer home delivery → Send delivery request**. Admin must first configure the inventory connection and branch mapping. Delivery can still be added later using a linked delivery sub-invoice.

For service-level assignments, mandatory reception checks, backjob credit rules, linked refunds/cancellations/delivery charges, and the phone dashboard, see [Service workflows](SERVICE-WORKFLOWS.md). Admin grants refund and cancellation permissions in each staff account; other accounts do not receive these grants by default.

Reception can select a branch tailor during payment, or choose Assign later. The invoice/receipt screen also offers Assign tailor before printing. Assignment and reassignment are available later from the branch dashboard, Sales List and Tracking page. Only active tailors who belong to that invoice's branch can be selected. Reassigning work that has already started requires a reason and keeps the work history.

**Print receipt / Save PDF** opens the narrow receipt layout: 80 mm paper with a 72 mm content area, following the supplied invoice reference. Print at 100% scale with browser headers and footers off. Paper height adapts to the invoice content; choose your printer's matching 80 mm roll setting.

**WhatsApp invoice** opens a message preview and the customer's phone number. **Save WhatsApp PDF** opens a separate 108 mm wide layout with larger text for viewing on phones. Choose **Save as PDF** in the browser, then use **Open WhatsApp** and attach the saved file manually. Review the message and press Send yourself. The receipt screen also has **WhatsApp PDF / mobile layout** for direct access. No messages are sent automatically. Eight-digit local phone numbers use Kuwait's 965 country code; international numbers include their country code.

Tailor progress is tracked separately from the existing invoice/delivery status. Reception continues to handle Prepared, Packed, Delivered and Closed in the usual sales workflow. Progress notes, assignment changes and work-status changes are retained in the job history and audit trail.

Keep the server terminal open while using the app. The compiled Flutter app is included under `public/pos`, and the standalone ZIP includes Node runtime dependencies, so Flutter and npm installation are not needed just to run that ZIP. A Git source checkout needs `npm ci --omit=dev`.

## Your data

The SQLite database and uploaded documents are stored in `data/`. Restarting the server keeps these records. Do not put `data/` or your real `.env` file in GitHub. Back up the entire data directory when the server is stopped; if backing up while running, use a proper SQLite backup method rather than copying only the main database file.

Browser account creation is disabled in every mode. The first Admin is provisioned locally or through private server environment variables; all subsequent account creation requires an authenticated Admin. Passwords are hashed with scrypt. Sessions use HttpOnly cookies and are invalidated when the password changes or access is disabled.

## Rebuild the Flutter screens

The Flutter source is in `frontend/`. To change the interface, install Flutter, then run:

```powershell
cd frontend
flutter pub upgrade
flutter analyze
flutter test --dart-define=API_URL=http://localhost
cd ..
npm run build
```

The build helper finds `flutter` on PATH. If needed, set `FLUTTER_BIN` to the full path to `flutter.bat` on Windows or `flutter` on Linux/macOS. Building updates `public/pos`. This command does not deploy anything.

## Upload it yourself later

Upload this standalone app folder to your own private repository or Node.js host. It includes the compiled Flutter assets and requires no build on the host. The start command is **`npm start`**. Use a host with a persistent disk and HTTPS; this version stores the database and files on disk and is not designed for an ephemeral serverless filesystem.

Configure the following private environment variables on the host:

```text
NODE_ENV=production
HOST=0.0.0.0
PUBLIC_URL=https://your-own-domain.example
DATA_DIR=/path/to/persistent/storage
ADMIN_NAME=Your name
ADMIN_USERNAME=admin
ADMIN_PASSWORD=your-private-password-with-at-least-12-characters
```

`PORT` is read from the host environment, or defaults to 3000. On an empty production database, the administrator is created from those private environment variables. After it exists, the bootstrap password can be removed from the host environment. It does not overwrite an existing account on restart. To reset staff passwords later, use Administration.

Run one application instance per SQLite data directory. Multiple branches and devices connect to that same server and share the database. Test printers and configure employee access before live branch use. K-NET and card entries currently record payments received externally. Customer delivery dispatch connects to inventory, and Home Service area pricing is read from booking; payment terminals and booking-order synchronization remain separate. Voucher/package balances, offline sales synchronization and shift reconciliation remain outside this first version.

The original 446 catalogue items came from the supplied Excel price list. Desktop screens follow the old POS layout. Phone and tablet layouts adapt to the available space. Prices are stored as integer fils and reports use Kuwait business dates.

## Install as an app, notifications and future mobile builds

See [App installation, notifications and Android/iOS roadmap](APP-AND-NOTIFICATIONS.md). The web app includes an install option in Account and a notification bell. Production device alerts require HTTPS, a running server and permission on each device.

Admin can configure working hours for every non-Admin role. Restrictions start disabled. See [Shift access](SHIFT-ACCESS.md) before enabling schedules; blocked verified attempts alert Admin only.
