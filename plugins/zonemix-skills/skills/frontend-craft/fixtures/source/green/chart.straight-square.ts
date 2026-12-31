import uPlot from 'uplot';
import { squarePoints } from '../charts/square-points';

export const options: uPlot.Options = {
  width: 600,
  height: 200,
  series: [
    {},
    {
      label: 'CPU',
      stroke: 'var(--kind-agent)',
      paths: uPlot.paths.linear!(),
      points: { show: true, paths: squarePoints },
    },
    {
      label: 'Jobs',
      fill: 'var(--kind-host)',
      paths: uPlot.paths.bars!({ size: [0.6] }),
      points: { show: false },
    },
  ],
};
