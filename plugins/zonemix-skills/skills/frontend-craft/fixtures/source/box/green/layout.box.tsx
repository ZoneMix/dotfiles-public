import type { ReactNode } from 'react';
import { Box } from '../primitives/Box';

export const Toolbar = ({ children }: { children: ReactNode }) => (
  <Box direction="row" gap="8">
    <Box as="nav" aria-label="Runs">{children}</Box>
    <p>3 runs <span>today</span></p>
  </Box>
);
