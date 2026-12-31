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
      paths: uPlot.paths.spline!(), // red
      points: { show: true, paths: squarePoints },
    },
  ],
};
