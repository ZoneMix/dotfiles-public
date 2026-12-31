import uPlot from 'uplot';

export function addLatency(chart: uPlot) {
  chart.addSeries({
    label: 'Latency',
    stroke: 'var(--kind-agent)',
    points: { show: true }, // red
  });
}
