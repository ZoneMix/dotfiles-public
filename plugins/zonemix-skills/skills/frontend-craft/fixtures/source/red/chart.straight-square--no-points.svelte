<script lang="ts">
  import uPlot from 'uplot';

  const series: uPlot.Series[] = [
    {},
    { label: 'Spend', stroke: 'var(--kind-cost)', width: 1 }, // red
  ];
</script>

<div data-chart={series.length}></div>
