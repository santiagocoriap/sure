import assert from "node:assert/strict";
import { test } from "node:test";
import { formatCurrency } from "../../../app/javascript/utils/format_currency.mjs";

const pesos = { symbol: "AR$", format: "%u%n", delimiter: ".", separator: ",", precision: 2 };
const euros = { symbol: "€", format: "%n %u", delimiter: ".", separator: ",", precision: 2 };

test("follows the currency's own separators and symbol", () => {
  assert.equal(formatCurrency(1234567.891, pesos), "AR$1.234.567,89");
  assert.equal(formatCurrency(1234.5, euros), "1.234,50 €");
});

test("puts the sign first and can leave out the cents", () => {
  assert.equal(formatCurrency(-14555.26, pesos, 0), "-AR$14.555");
});
