# API

Base address: `http://127.0.0.1:4310`. Requests and answers are JSON. Amounts are decimal
numbers with at most two decimals, and times are ISO 8601.

Sign in with `POST /auth/login` and send the token with every other request:

```http
Authorization: Bearer <token>
```

Errors have one form. Some add details, such as `available` for missing stock:

```json
{ "error": "INSUFFICIENT_STOCK", "message": "Only 2 left in stock", "available": 2 }
```

| Status | Meaning |
| --- | --- |
| 400 | The input is not valid |
| 401 | Not signed in, or the session has ended |
| 403 | Not allowed for this role, origin or host |
| 404 | Not found |
| 409 | The current state does not allow it |
| 413, 415 | The body is too large or not JSON |
| 429 | Too many attempts |

## Endpoints

"Everyone" means every signed-in user. "Admin" means administrators only.

| Method and path | Who | Purpose |
| --- | --- | --- |
| `GET /health` | Public | Check that the API runs |
| `GET /auth/setup-status` | Public | Whether an administrator must be created |
| `POST /auth/setup` | Setup code | Create the first administrator, once |
| `POST /auth/login` | Public | Get a token |
| `POST /auth/logout`, `GET /auth/me` | Everyone | End the session, read the own account |
| `POST /auth/change-password` | Everyone | Needs the current password, ends other sessions |
| `GET, POST /users`, `PUT, DELETE /users/:id` | Admin | Manage accounts |
| `GET /users/:id` | Everyone | Workers can read only themselves |
| `GET, POST /customers`, `GET, PUT /customers/:id` | Everyone | Customers |
| `GET /customers/deleted` | Admin | Hidden customers |
| `POST /customers/:id/archive` | Admin | Hide a customer and keep the history |
| `DELETE /customers/:id` | Admin | Remove a customer who has no history |
| `GET /platforms`, `GET /platforms/:id` | Everyone | Stations |
| `POST /platforms`, `PUT, DELETE /platforms/:id`, `PATCH /platforms/:id/price` | Admin | Manage stations |
| `GET /products`, `GET /products/:id` | Everyone | Products and stock |
| `POST /products`, `PUT, DELETE /products/:id` | Admin | Manage products |
| `GET /sessions`, `GET /sessions/active`, `GET /sessions/:id` | Everyone | Playing sessions |
| `POST /sessions/start` | Everyone | `customer_id`, `platform_id`, optional `start_time`, `open_order` |
| `POST /sessions/:id/stop` | Everyone | Optional `end_time`, `add_to_order` |
| `PUT, DELETE /sessions/:id` | Admin | Correct or remove an unbilled session |
| `GET /orders`, `GET /orders/:id`, `GET /orders/:id/items` | Everyone | `?include=details` adds customer and lines |
| `POST /orders/open` | Everyone | Open a customer's bill |
| `PUT /orders/:id` | Everyone | `discount`, `note`, or `status: "cancelled"` |
| `POST /orders/:id/add-session`, `DELETE /orders/:id/sessions/:sessionId` | Everyone | Sessions on the bill |
| `POST /orders/:id/add-product`, `POST /orders/:id/update-product-qty` | Everyone | Products on the bill |
| `POST /orders/:id/checkout` | Everyone | `payment_method`, `amount_given`, `discount_amount` |
| `POST /orders/:id/undo-checkout` | Everyone | Undo a payment, see below |
| `POST /orders/:id/complete` | Everyone | Mark a paid order as completed, see below |
| `DELETE /orders/:id` | Admin | Remove an order that was never paid |
| `GET /cash/drawer`, `POST /cash/drawer-in`, `POST /cash/drawer-out` | Admin | Cash drawer |
| `POST /cash/close-shift` | Admin | Close the shift with an optional `counted_amount` |
| `GET /cash/payments`, `GET /cash/report/daily`, `/monthly`, `/range` | Admin | Cash payments |
| `GET /reports/summary?from=YYYY-MM-DD&to=YYYY-MM-DD` | Admin | Sales statistics |

The exact table, with the permission of each route, is in
[backend/src/routes/index.js](../backend/src/routes/index.js).

### Paid, completed and undone orders

Checkout sets an order to `paid`. `complete` changes a paid order to `completed`. That is only a
label: it does not lock the order and does not change the time limit for undoing the payment.

`undo-checkout` works on `paid` and `completed` orders. It opens the order again, keeps its
discount, and marks the receipt and the cash payment as voided. It is refused with 409 when

- more than 20 minutes have passed since checkout,
- the cash shift of a cash payment has been closed, or the drawer no longer holds enough cash,
- the customer already has another open order, or
- the customer was deleted.
