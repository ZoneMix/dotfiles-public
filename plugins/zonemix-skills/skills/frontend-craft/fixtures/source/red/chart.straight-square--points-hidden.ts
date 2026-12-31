import uPlot from 'uplot';
import { squarePoints } from '../charts/square-points';

export const series: uPlot.Series[] = [
  {},
  {
    label: 'Requests',
    stroke: 'var(--kind-host)',
    points: { show: false, paths: squarePoints }, // red
  },
];
