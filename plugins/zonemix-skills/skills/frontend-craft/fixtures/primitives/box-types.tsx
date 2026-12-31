import { Box } from '../../primitives';

const wider: { className?: string } = { className: 'p-4' };

export const Refused = () => (
  <>
    {/* @ts-expect-error a length is not a token */}
    <Box gap="13px" />
    {/* @ts-expect-error a number is not a token */}
    <Box gap={16} />
    {/* @ts-expect-error 32 is a gap between page sections, never padding */}
    <Box padding="32" />
    {/* @ts-expect-error a colour is not a surface */}
    <Box surface="#ffffff" />
    {/* @ts-expect-error a class goes round the tokens */}
    <Box className="p-4" />
    {/* @ts-expect-error a class spread in goes round them too */}
    <Box {...wider} />
    {/* @ts-expect-error an inline style goes round the tokens */}
    <Box style={{ gap: 13 }} />
    {/* @ts-expect-error inline text is not layout */}
    <Box as="span" />
    {/* @ts-expect-error a nav has no href */}
    <Box as="nav" href="/" />
  </>
);

export const Accepted = () => (
  <Box as="main" width="page" gap="32" aria-label="Runs" data-user-content="">
    <Box as="ul" direction="row" align="center" justify="between" wrap gap="8" onClick={(e) => e.currentTarget.focus()}>
      <Box as="li" value={3} grow padding="8" paddingX="16" surface="card" radius="card" border>
        Run 3
      </Box>
    </Box>
  </Box>
);
