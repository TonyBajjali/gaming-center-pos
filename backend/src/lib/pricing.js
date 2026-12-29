/**
 * Pricing rules of the gaming center, kept as pure functions.
 * All amounts are whole cents.
 */

/** Playing time is rounded to the nearest minute. */
function billableMinutes(start, end) {
  return Math.max(0, Math.round((end.getTime() - start.getTime()) / 60_000));
}

/**
 * The price is proportional to the minutes played and rounded UP to the next
 * whole currency unit. Integer arithmetic matters here: with floats,
 * (minutes / 60) * rate can land a hair above a whole number and charge one
 * unit too much.
 */
function sessionPriceCents(minutes, pricePerHourCents) {
  return Math.ceil((minutes * pricePerHourCents) / 6000) * 100;
}

/** A discount never makes an order negative. */
function orderTotalCents(subtotalCents, discountCents) {
  return Math.max(0, subtotalCents - discountCents);
}

module.exports = { billableMinutes, sessionPriceCents, orderTotalCents };
