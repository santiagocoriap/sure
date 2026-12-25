import * as d3 from "d3";

// Renderers for analytics_chart_controller. Each one gets the same context
// ({ svg, width, height, data, money, compact, tip, animate }) and draws one
// chart form. Colours arrive as CSS values, so charts follow the theme.

const AXIS_CLASS = "text-secondary fill-current";
const GRID = "var(--color-surface-inset-hover)";
const SURFACE = "var(--color-container)";
const DURATION = 500;

const grow = (selection, animate, start, end) => {
  if (!animate) return end(selection);
  start(selection);
  return end(selection.transition().duration(DURATION).ease(d3.easeCubicOut));
};

function yAxis(ctx, y, { left, right, format, ticks = 4 }) {
  const { svg, width } = ctx;
  const rows = svg
    .append("g")
    .attr("aria-hidden", "true")
    .selectAll("g")
    .data(y.ticks(ticks))
    .join("g")
    .attr("transform", (d) => `translate(0,${y(d)})`);
  rows
    .append("line")
    .attr("x1", left)
    .attr("x2", width - right)
    .attr("stroke", GRID)
    .attr("stroke-width", 1);
  rows
    .append("text")
    .attr("class", `${AXIS_CLASS} privacy-sensitive`)
    .attr("x", left - 8)
    .attr("dy", "0.32em")
    .attr("text-anchor", "end")
    .style("font-size", "11px")
    .text(format);
}

// Draws every label that fits, always starting with the first.
function xLabels(ctx, labels, position, step, { minGap = 44, maxChars = 14 } = {}) {
  const every = Math.max(1, Math.ceil(minGap / step));
  ctx.svg
    .append("g")
    .attr("aria-hidden", "true")
    .selectAll("text")
    .data(labels.map((label, index) => ({ label, index })).filter((d) => d.index % every === 0))
    .join("text")
    .attr("class", AXIS_CLASS)
    .attr("x", (d) => position(d.index))
    .attr("y", ctx.height - 6)
    .attr("text-anchor", "middle")
    .style("font-size", "11px")
    .text((d) => (d.label.length > maxChars ? `${d.label.slice(0, maxChars - 1)}…` : d.label));
}

function hitArea(ctx, selection, content, href) {
  selection
    .on("pointermove", (event, d) => ctx.tip.show(event, content(d)))
    .on("pointerleave", () => ctx.tip.hide());
  if (href) {
    selection
      .filter((d) => href(d))
      .style("cursor", "pointer")
      .on("click", (_event, d) => ctx.visit(href(d)));
  }
}

function lineChart(ctx, { labels, series, format, tooltipTitle, zero = true }) {
  const margin = { top: 12, right: 12, bottom: 26, left: 62 };
  const all = series.flatMap((s) => s.points.map((p) => p.value));
  const y = d3
    .scaleLinear()
    .domain([zero ? 0 : d3.min(all) * 0.95, (d3.max(all) || 1) * 1.05])
    .nice(4)
    .range([ctx.height - margin.bottom, margin.top]);
  const x = d3
    .scaleLinear()
    .domain([0, Math.max(1, labels.length - 1)])
    .range([margin.left + 4, ctx.width - margin.right]);
  yAxis(ctx, y, { ...margin, format });
  xLabels(ctx, labels, x, x(1) - x(0));

  const line = d3
    .line()
    .x((p) => x(p.index))
    .y((p) => y(p.value))
    .curve(d3.curveMonotoneX);

  for (const s of series) {
    if (s.area) {
      const id = `area-${Math.random().toString(36).slice(2)}`;
      const gradient = ctx.svg.append("linearGradient").attr("id", id).attr("x2", 0).attr("y2", 1);
      gradient.append("stop").attr("stop-color", s.color).attr("stop-opacity", 0.22);
      gradient.append("stop").attr("offset", 1).attr("stop-color", s.color).attr("stop-opacity", 0);
      ctx.svg
        .append("path")
        .attr("fill", `url(#${id})`)
        .attr("d", d3.area().x((p) => x(p.index)).y0(y(y.domain()[0])).y1((p) => y(p.value)).curve(d3.curveMonotoneX)(s.points));
    }
    const path = ctx.svg
      .append("path")
      .attr("fill", "none")
      .attr("stroke", s.color)
      .attr("stroke-width", 2)
      .attr("stroke-linecap", "round")
      .attr("stroke-dasharray", s.dashed ? "2 6" : null)
      .attr("d", line(s.points));
    if (ctx.animate && !s.dashed) {
      const length = path.node().getTotalLength();
      path
        .attr("stroke-dasharray", `${length} ${length}`)
        .attr("stroke-dashoffset", length)
        .transition()
        .duration(DURATION * 1.5)
        .attr("stroke-dashoffset", 0)
        .on("end", () => path.attr("stroke-dasharray", null));
    }
    const last = s.points[s.points.length - 1];
    if (last && s.dot) {
      ctx.svg.append("circle").attr("cx", x(last.index)).attr("cy", y(last.value)).attr("r", 4).attr("fill", s.color).attr("stroke", SURFACE).attr("stroke-width", 2);
    }
  }

  const guide = ctx.svg.append("line").attr("y1", margin.top).attr("y2", ctx.height - margin.bottom).attr("stroke", "var(--color-gray-400)").attr("stroke-width", 1).style("opacity", 0);
  ctx.svg
    .append("rect")
    .attr("x", margin.left)
    .attr("width", Math.max(0, ctx.width - margin.left - margin.right))
    .attr("height", ctx.height)
    .attr("fill", "transparent")
    .on("pointermove", (event) => {
      const index = Math.min(labels.length - 1, Math.max(0, Math.round(x.invert(d3.pointer(event)[0]))));
      guide.attr("x1", x(index)).attr("x2", x(index)).style("opacity", 0.6);
      const rows = series.flatMap((s) => {
        const point = s.points.find((p) => p.index === index);
        return point && !(s.dashed && s.points[0] === point) ? [{ color: s.color, name: s.name, value: format === ctx.compact ? ctx.money(point.value) : format(point.value) }] : [];
      });
      ctx.tip.show(event, { title: tooltipTitle ? tooltipTitle(index) : labels[index], rows });
    })
    .on("pointerleave", () => {
      guide.style("opacity", 0);
      ctx.tip.hide();
    });
}

const renderers = {
  // { values, color }: a small line without axes
  spark(ctx) {
    const { values, color } = ctx.data;
    const x = d3.scaleLinear().domain([0, values.length - 1]).range([2, ctx.width - 5]);
    const y = d3.scaleLinear().domain([Math.min(0, d3.min(values)), d3.max(values) || 1]).range([ctx.height - 4, 5]);
    const line = d3.line().x((_d, i) => x(i)).y((d) => y(d)).curve(d3.curveMonotoneX);
    ctx.svg.append("path").attr("d", line(values)).attr("fill", "none").attr("stroke", color).attr("stroke-width", 1.5).attr("stroke-linecap", "round");
    ctx.svg.append("circle").attr("cx", x(values.length - 1)).attr("cy", y(values[values.length - 1])).attr("r", 2.5).attr("fill", color);
  },

  // { labels, current, previous, forecast, names, colors }
  pace(ctx) {
    const { labels, current, previous, forecast, names, colors } = ctx.data;
    const points = (values, from = 0) => values.map((value, i) => ({ index: i + from, value }));
    lineChart(ctx, {
      labels,
      format: ctx.compact,
      series: [
        { name: names.previous, color: colors.previous, points: points(previous) },
        { name: names.forecast, color: colors.current, dashed: true, points: points(forecast, current.length - 1) },
        { name: names.current, color: colors.current, area: true, dot: true, points: points(current) },
      ].filter((s) => s.points.length > 0),
    });
  },

  // { labels, series: [{ name, color, values }] }
  index(ctx) {
    lineChart(ctx, {
      labels: ctx.data.labels,
      zero: false,
      format: (value) => Math.round(value).toString(),
      series: ctx.data.series.map((s) => ({
        name: s.name,
        color: s.color,
        dot: true,
        points: s.values.map((value, index) => ({ value, index })).filter((p) => p.value !== null),
      })),
    });
  },

  // { series: [{ key, name, color }], rows: [{ label, title, values, faded }] }
  groups(ctx) {
    const { series, rows } = ctx.data;
    const margin = { top: 12, right: 8, bottom: 26, left: 62 };
    const x = d3.scaleBand().domain(d3.range(rows.length)).range([margin.left, ctx.width - margin.right]).padding(0.3);
    const inner = d3.scaleBand().domain(series.map((s) => s.key)).range([0, x.bandwidth()]).padding(0.08);
    const y = d3
      .scaleLinear()
      .domain([0, d3.max(rows, (r) => d3.max(series, (s) => r.values[s.key])) || 1])
      .nice(4)
      .range([ctx.height - margin.bottom, margin.top]);
    yAxis(ctx, y, { ...margin, format: ctx.compact });
    xLabels(ctx, rows.map((r) => r.label), (i) => x(i) + x.bandwidth() / 2, x.step(), { minGap: 34 });
    const group = ctx.svg.append("g").selectAll("g").data(rows).join("g").attr("transform", (_d, i) => `translate(${x(i)},0)`);
    const width = Math.min(inner.bandwidth(), 28);
    const bars = group
      .selectAll("rect")
      .data((row) => series.map((s) => ({ ...s, value: row.values[s.key], row })))
      .join("rect")
      .attr("x", (d) => inner(d.key) + (inner.bandwidth() - width) / 2)
      .attr("width", width)
      .attr("rx", Math.min(4, width / 2))
      .attr("fill", (d) => d.color)
      .attr("fill-opacity", (d) => (d.row.faded ? 0.5 : 1));
    grow(
      bars,
      ctx.animate,
      (s) => s.attr("y", y(0)).attr("height", 0),
      (s) => s.attr("y", (d) => (d.value > 0 ? Math.min(y(d.value), y(0) - 2) : y(0))).attr("height", (d) => (d.value > 0 ? Math.max(2, y(0) - y(d.value)) : 0)),
    );
    const cover = group.append("rect").attr("x", -(x.step() - x.bandwidth()) / 2).attr("width", x.step()).attr("height", ctx.height).attr("fill", "transparent");
    hitArea(
      ctx,
      cover,
      (row) => ({ title: row.title, rows: series.map((s) => ({ color: s.color, name: s.name, value: ctx.money(row.values[s.key]) })), note: row.note }),
      (row) => row.href,
    );
  },

  // { keys: [{ id, name, color }], rows: [{ label, title, values }] }
  stack(ctx) {
    const { keys, rows } = ctx.data;
    const margin = { top: 12, right: 8, bottom: 26, left: 62 };
    const value = (row, key) => row.values[key.id] || 0;
    const total = (row) => d3.sum(keys, (key) => value(row, key));
    const x = d3.scaleBand().domain(d3.range(rows.length)).range([margin.left, ctx.width - margin.right]).padding(0.35);
    const y = d3.scaleLinear().domain([0, d3.max(rows, total) || 1]).nice(4).range([ctx.height - margin.bottom, margin.top]);
    const width = Math.min(x.bandwidth(), 56);
    yAxis(ctx, y, { ...margin, format: ctx.compact });
    xLabels(ctx, rows.map((r) => r.label), (i) => x(i) + x.bandwidth() / 2, x.step(), { minGap: 34 });

    const group = ctx.svg.append("g").selectAll("g").data(rows).join("g").attr("transform", (_d, i) => `translate(${x(i) + (x.bandwidth() - width) / 2},0)`);
    const segments = group
      .selectAll("rect")
      .data((row) => {
        let base = 0;
        return keys.map((key) => {
          const from = base;
          base += value(row, key);
          return { key, row, from, to: base };
        }).filter((d) => d.to > d.from);
      })
      .join("rect")
      .attr("width", width)
      .attr("rx", 3)
      .attr("fill", (d) => d.key.color);
    // The 2px taken from each segment is the gap that separates neighbours.
    const size = (d) => Math.max(1, y(d.from) - y(d.to) - 2);
    grow(segments, ctx.animate, (s) => s.attr("y", y(0)).attr("height", 0), (s) => s.attr("y", (d) => y(d.to)).attr("height", size));
    const cover = group.append("rect").attr("x", -(x.step() - width) / 2).attr("width", x.step()).attr("height", ctx.height).attr("fill", "transparent");
    hitArea(
      ctx,
      cover,
      (row) => ({
        title: row.title,
        rows: keys.filter((key) => value(row, key) > 0).reverse().map((key) => ({ color: key.color, name: key.name, value: ctx.money(value(row, key)) })),
        total: { name: ctx.data.total, value: ctx.money(total(row)) },
      }),
      (row) => row.href,
    );
  },

  // [{ label, title, value, color, note, href }], null values are gaps
  bars(ctx) {
    const rows = ctx.data;
    const margin = { top: 12, right: 8, bottom: 26, left: 62 };
    const x = d3.scaleBand().domain(d3.range(rows.length)).range([margin.left, ctx.width - margin.right]).padding(rows.length > 20 ? 0.2 : 0.35);
    const low = Math.min(0, d3.min(rows, (r) => r.value) || 0);
    const y = d3.scaleLinear().domain([low, d3.max(rows, (r) => r.value) || 1]).nice(4).range([ctx.height - margin.bottom, margin.top]);
    const width = Math.min(x.bandwidth(), 48);
    yAxis(ctx, y, { ...margin, format: ctx.compact });
    xLabels(ctx, rows.map((r) => r.label), (i) => x(i) + x.bandwidth() / 2, x.step(), { minGap: ctx.data[0]?.gap || 30 });
    const bars = ctx.svg
      .append("g")
      .selectAll("rect")
      .data(rows)
      .join("rect")
      .attr("x", (_d, i) => x(i) + (x.bandwidth() - width) / 2)
      .attr("width", width)
      .attr("rx", Math.min(4, width / 2))
      .attr("fill", (d) => d.color);
    grow(bars, ctx.animate, (s) => s.attr("y", y(0)).attr("height", 0), (s) => s.attr("y", (d) => y(Math.max(0, d.value || 0))).attr("height", (d) => (d.value ? Math.max(2, Math.abs(y(d.value) - y(0))) : 0)));
    const cover = ctx.svg.append("g").selectAll("rect").data(rows).join("rect").attr("x", (_d, i) => x(i) - (x.step() - x.bandwidth()) / 2).attr("width", x.step()).attr("height", ctx.height).attr("fill", "transparent");
    hitArea(ctx, cover, (d) => ({ title: d.title || d.label, rows: d.value === null ? [] : [{ color: d.color, name: d.name, value: ctx.money(d.value) }], note: d.note }), (d) => d.href);
  },

  // [{ label, value, color, total, href }]: each bar starts where the last one ended
  bridge(ctx) {
    const margin = { top: 24, right: 8, bottom: 26, left: 62 };
    let level = 0;
    const rows = ctx.data.map((d) => {
      const from = d.total ? 0 : level;
      const to = d.total ? d.value : level + d.value;
      level = to;
      return { ...d, from, to };
    });
    const x = d3.scaleBand().domain(d3.range(rows.length)).range([margin.left, ctx.width - margin.right]).padding(0.3);
    const y = d3
      .scaleLinear()
      .domain([Math.min(0, d3.min(rows, (d) => Math.min(d.from, d.to))), d3.max(rows, (d) => Math.max(d.from, d.to)) || 1])
      .nice(4)
      .range([ctx.height - margin.bottom, margin.top]);
    const width = Math.min(x.bandwidth(), 72);
    const left = (i) => x(i) + (x.bandwidth() - width) / 2;
    yAxis(ctx, y, { ...margin, format: ctx.compact });
    xLabels(ctx, rows.map((r) => r.label), (i) => x(i) + x.bandwidth() / 2, x.step(), { minGap: 46, maxChars: Math.max(5, Math.floor(x.step() / 6.5)) });
    ctx.svg.append("g").selectAll("line").data(rows.slice(0, -1)).join("line")
      .attr("x1", (_d, i) => left(i) + width).attr("x2", (_d, i) => left(i + 1))
      .attr("y1", (d) => y(d.to)).attr("y2", (d) => y(d.to)).attr("stroke", "var(--color-gray-400)").attr("stroke-dasharray", "2 3");
    const bars = ctx.svg.append("g").selectAll("rect").data(rows).join("rect").attr("x", (_d, i) => left(i)).attr("width", width).attr("rx", 4).attr("fill", (d) => d.color);
    grow(bars, ctx.animate, (s) => s.attr("y", (d) => y(d.from)).attr("height", 0), (s) => s.attr("y", (d) => y(Math.max(d.from, d.to))).attr("height", (d) => Math.max(2, Math.abs(y(d.from) - y(d.to)))));
    if (x.step() > 52) {
      ctx.svg.append("g").attr("aria-hidden", "true").selectAll("text").data(rows).join("text")
        .attr("class", "text-primary fill-current privacy-sensitive").attr("x", (_d, i) => left(i) + width / 2).attr("y", (d) => y(Math.max(d.from, d.to)) - 6)
        .attr("text-anchor", "middle").style("font-size", "11px").style("font-weight", 500).text((d) => ctx.compact(d.value));
    }
    const cover = ctx.svg.append("g").selectAll("rect").data(rows).join("rect").attr("x", (_d, i) => x(i) - (x.step() - x.bandwidth()) / 2).attr("width", x.step()).attr("height", ctx.height).attr("fill", "transparent");
    hitArea(ctx, cover, (d) => ({ title: d.label, rows: [{ color: d.color, name: d.name || "", value: ctx.money(d.value) }], note: d.note }), (d) => d.href);
  },

  // { days: [{ date, value, level, title, href }], weekdays, colors, empty }
  calendar(ctx) {
    const { days, weekdays, months, colors, empty } = ctx.data;
    const left = 32;
    const top = 20;
    const parse = d3.timeParse("%Y-%m-%d");
    const first = d3.timeMonday.floor(parse(days[0].date));
    const cells = days.map((d) => {
      const date = parse(d.date);
      return { ...d, column: d3.timeMonday.count(first, date), row: (date.getDay() + 6) % 7, day: date };
    });
    const columns = cells[cells.length - 1].column + 1;
    const step = Math.min(26, (ctx.height - top) / 7, (ctx.width - left) / Math.max(columns, 20));
    const size = Math.max(3, step - 3);
    ctx.svg.append("g").attr("aria-hidden", "true").selectAll("text").data(weekdays).join("text")
      .attr("class", AXIS_CLASS).attr("x", 0).attr("y", (_d, i) => top + i * step + size / 2).attr("dy", "0.32em").style("font-size", "10px").text((d, i) => (i % 2 === 0 ? d : ""));
    const starts = cells.filter((d, i) => i === 0 || d.day.getDate() === 1).filter((d, i, all) => i === 0 || d.column - all[i - 1].column > 2);
    ctx.svg.append("g").attr("aria-hidden", "true").selectAll("text").data(starts).join("text")
      .attr("class", AXIS_CLASS).attr("x", (d) => left + d.column * step).attr("y", 10).style("font-size", "11px").text((d) => months[d.day.getMonth()]);
    const squares = ctx.svg.append("g").selectAll("rect").data(cells).join("rect")
      .attr("x", (d) => left + d.column * step).attr("y", (d) => top + d.row * step).attr("width", size).attr("height", size).attr("rx", Math.min(4, size / 4)).attr("fill", (d) => colors[d.level]);
    if (ctx.animate) squares.style("opacity", 0).transition().delay((d) => d.column * 8).duration(200).style("opacity", 1);
    hitArea(ctx, squares, (d) => ({ title: d.title, rows: d.value > 0 ? [{ color: colors[d.level], name: "", value: ctx.money(d.value) }] : [], note: d.value > 0 ? null : empty }), (d) => d.href);
  },
};

export default renderers;
