import type { ReactNode } from 'react';

export type AsyncResult<T> =
  | { status: 'pending' }
  | { status: 'error'; error: unknown }
  | { status: 'success'; data: T };

export type AsyncViewProps<T> = {
  result: AsyncResult<T>;
  skeleton: ReactNode;
  empty: ReactNode;
  error: (error: unknown) => ReactNode;
  children: (data: T) => ReactNode;
  isEmpty?: (data: T) => boolean;
};

type ViewState = 'loading' | 'error' | 'empty' | 'data';

const emptyArray = (data: unknown) => Array.isArray(data) && data.length === 0;

const view = (state: ViewState, body: ReactNode) => (
  <div aria-busy={state === 'loading'} data-state={state}>
    {body}
  </div>
);

export function AsyncView<T>({ result, skeleton, empty, error, children, isEmpty = emptyArray }: AsyncViewProps<T>) {
  if (result.status === 'pending') return view('loading', <div data-skeleton="">{skeleton}</div>);
  if (result.status === 'error') return view('error', error(result.error));
  if (isEmpty(result.data)) return view('empty', <div data-empty="">{empty}</div>);
  return view('data', children(result.data));
}
