import { Controller } from "@hotwired/stimulus";
import * as d3 from "d3";
import renderers from "utils/analytics_charts";
import { CHART_TOOLTIP_CONTEXT_CLASSES, CHART_TOOLTIP_VALUE_CLASSES, createChartTooltip } from "utils/chart_tooltip";
import { formatCurrency, withSymbol } from "utils/format_currency";

// Connects to data-controller="analytics-chart"
//
// Draws one chart of the Analytics and Trips pages. The server sends the
// figures; `kind` names the renderer in utils/analytics_charts.
export default class extends Controller {
  static values = { kind: String, currency: Object };
  // The figures are an array or an object, by kind, so they are no Stimulus value.

  connect() {
    this.figures = JSON.parse(this.element.dataset.analyticsChartData);
    this.tooltip = createChartTooltip(document.body);
    this.width = 0;
    this.height = 0;
    this.observer = new ResizeObserver(() => {
      cancelAnimationFrame(this.frame);
      this.frame = requestAnimationFrame(() => this.draw());
    });
    this.observer.observe(this.element);
  }

  disconnect() {
    cancelAnimationFrame(this.frame);
    this.observer.disconnect();
    this.tooltip.remove();
    this.svg?.remove();
    this.svg = null;
  }

  draw() {
    const { clientWidth: width, clientHeight: height } = this.element;
    if (width < 30 || height < 20 || (width === this.width && height === this.height)) return;

    // Only the first drawing moves: a resize redraws at every step.
    const animate = this.width === 0 && !window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    this.width = width;
    this.height = height;
    this.svg?.remove();
    this.svg = d3.select(this.element).append("svg").attr("width", width).attr("height", height).attr("aria-hidden", "true");
    renderers[this.kindValue]({
      svg: this.svg,
      width,
      height,
      data: this.figures,
      animate,
      money: this.money,
      compact: this.compact,
      visit: (href) => window.Turbo.visit(href),
      tip: { show: this.showTooltip, hide: this.hideTooltip },
    });
  }

  money = (value) => formatCurrency(value, this.currencyValue, Math.abs(value) >= 1000 ? 0 : this.currencyValue.precision);

  compact = (value) => {
    const size = Math.abs(value);
    const [divisor, suffix] = [[1e9, "B"], [1e6, "M"], [1e3, "k"]].find(([limit]) => size >= limit) || [1, ""];
    const short = size / divisor;
    return withSymbol(value, `${Number(short.toFixed(short < 10 && divisor > 1 ? 1 : 0))}${suffix}`, this.currencyValue);
  };

  showTooltip = (event, { title, rows = [], total, note }) => {
    const line = (row, strong = false) => {
      const element = document.createElement("div");
      element.className = "flex items-center justify-between gap-4";
      const name = element.appendChild(document.createElement("span"));
      name.className = "flex items-center gap-2 text-secondary";
      if (row.color) {
        const dot = name.appendChild(document.createElement("span"));
        dot.className = "w-2 h-2 rounded-full shrink-0";
        dot.style.background = row.color;
      }
      name.append(row.name || "");
      const value = element.appendChild(document.createElement("span"));
      value.className = `${CHART_TOOLTIP_VALUE_CLASSES}${strong ? " text-primary" : ""}`;
      value.textContent = row.value;
      return element;
    };
    const heading = document.createElement("div");
    heading.className = CHART_TOOLTIP_CONTEXT_CLASSES;
    heading.textContent = title;
    const parts = [heading, ...rows.map((row) => line(row))];
    if (total) parts.push(line(total, true));
    if (note) {
      const text = document.createElement("div");
      text.className = "text-xs text-secondary";
      text.textContent = note;
      parts.push(text);
    }
    this.tooltip.replaceChildren(...parts);
    this.tooltip.style.display = "block";

    const box = this.tooltip.getBoundingClientRect();
    const edge = document.documentElement.clientWidth;
    const x = event.clientX + 14 + box.width > edge ? Math.max(8, event.clientX - box.width - 14) : event.clientX + 14;
    this.tooltip.style.left = `${x + window.scrollX}px`;
    this.tooltip.style.top = `${Math.max(8, event.clientY - box.height / 2) + window.scrollY}px`;
  };

  hideTooltip = () => {
    this.tooltip.style.display = "none";
  };
}
