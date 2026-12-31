import type { CSSProperties, ReactNode } from 'react';

export type LinkRowProps = {
  as: 'li' | 'tr' | 'div';
  href: string;
  label: ReactNode;
  cue: ReactNode;
  children?: ReactNode;
};

const row: CSSProperties = { position: 'relative' };
const hitArea: CSSProperties = { position: 'absolute', inset: 0 };

export function LinkRow({ as, href, label, cue, children }: LinkRowProps) {
  const link = (
    <a href={href}>
      {label}
      <span aria-hidden="true" style={hitArea} />
    </a>
  );
  const rowCue = <span data-row-cue="" aria-hidden="true">{cue}</span>;

  if (as === 'tr') {
    return (
      <tr style={row}>
        <td>{link}</td>
        {children}
        <td>{rowCue}</td>
      </tr>
    );
  }
  const Row = as;
  return (
    <Row style={row} role={as === 'div' ? 'row' : undefined}>
      {link}
      {children}
      {rowCue}
    </Row>
  );
}
