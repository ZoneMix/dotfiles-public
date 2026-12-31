import { createElement, type ComponentPropsWithRef, type CSSProperties } from 'react';

export const BOX_ELEMENTS = ['div', 'section', 'article', 'aside', 'header', 'footer', 'main', 'nav', 'ul', 'ol', 'li'] as const;

export type BoxElement = (typeof BOX_ELEMENTS)[number];
export type Space = '0' | '4' | '8' | '16' | '24';
export type SectionSpace = '32' | '48';
export type Surface = 'page' | 'card' | 'inset';
export type Radius = 'none' | 'control' | 'card';
export type Width = 'page' | 'form';

const ALIGN = { start: 'flex-start', center: 'center', end: 'flex-end', stretch: 'stretch', baseline: 'baseline' } as const;
const JUSTIFY = { start: 'flex-start', center: 'center', end: 'flex-end', between: 'space-between' } as const;

type TokenProps = {
  direction?: 'row' | 'column';
  align?: keyof typeof ALIGN;
  justify?: keyof typeof JUSTIFY;
  wrap?: boolean;
  grow?: boolean;
  gap?: Space | SectionSpace;
  padding?: Space;
  paddingX?: Space;
  paddingY?: Space;
  surface?: Surface;
  radius?: Radius;
  border?: boolean;
  width?: Width;
};

type Closed = { className?: never; style?: never };

export type BoxProps<E extends BoxElement = 'div'> = { as?: E } & TokenProps & Closed & Omit<ComponentPropsWithRef<E>, 'as' | keyof TokenProps | keyof Closed>;

const space = (step?: Space | SectionSpace) => (step === undefined ? undefined : `var(--space-${step})`);

function layout({ direction = 'column', align, justify, wrap, grow, gap, width }: TokenProps): CSSProperties {
  return {
    display: 'flex',
    flexDirection: direction,
    alignItems: align && ALIGN[align],
    justifyContent: justify && JUSTIFY[justify],
    flexWrap: wrap ? 'wrap' : undefined,
    flex: grow ? '1 1 0' : undefined,
    minWidth: 0,
    gap: space(gap),
    boxSizing: 'border-box',
    width: width && '100%',
    maxWidth: width && `var(--width-${width})`,
    marginBlock: 0,
    marginInline: width === 'page' ? 'auto' : 0,
  };
}

function look({ padding, paddingX = padding, paddingY = padding, surface, radius, border }: TokenProps): CSSProperties {
  return {
    paddingInline: space(paddingX) ?? 0,
    paddingBlock: space(paddingY) ?? 0,
    background: surface && `var(--surface-${surface})`,
    borderRadius: radius && `var(--radius-${radius})`,
    border: border ? '1px solid var(--border-subtle)' : undefined,
  };
}

export function Box<E extends BoxElement = 'div'>(props: BoxProps<E>) {
  const { as = 'div', direction, align, justify, wrap, grow, gap, padding, paddingX, paddingY, surface, radius, border, width, ...rest } = props as BoxProps;
  const style = { ...layout({ direction, align, justify, wrap, grow, gap, width }), ...look({ padding, paddingX, paddingY, surface, radius, border }) };
  return createElement(as, { ...rest, style });
}
