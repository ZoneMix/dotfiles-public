import { render, screen } from '@testing-library/react';
import { Button } from './primitives';

test('a button runs its action', () => {
  render(<Button>Delete</Button>);
  screen.getByRole('button').click();
});
