import { Card } from './card';

export const Panel = ({ tone }: { tone: string }) => (
  <div className="bg-pair-hover">
    <span className={tone}>surface from a variable</span>
    <span className="text-pair-subtle" style={{ background: 'var(--color-pair-hover)' }}>inline style</span>
    <span className="text-pair-subtle bg-pair-hover/50">colour-mixed surface</span>
    <Card>
      <span className="text-pair-subtle">surface from a component</span>
    </Card>
  </div>
);
