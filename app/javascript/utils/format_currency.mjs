// Writes an amount the way Money#format does on the server. `options` is
// ApplicationHelper#currency_format_values.
export function formatCurrency(value, options, digits = options.precision) {
  const { symbol, format, delimiter, separator } = options;
  const [whole, cents] = Math.abs(value).toFixed(digits).split(".");
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, delimiter);
  return withSymbol(value, cents ? `${grouped}${separator}${cents}` : grouped, { symbol, format });
}

export function withSymbol(value, text, { symbol, format }) {
  return (value < 0 ? "-" : "") + format.replace("%u", () => symbol).replace("%n", () => text);
}
