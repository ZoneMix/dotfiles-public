import { useCallback, useSyncExternalStore } from 'react';

const writes = new Set<() => void>();

function subscribe(onChange: () => void) {
  writes.add(onChange);
  window.addEventListener('popstate', onChange);
  return () => {
    writes.delete(onChange);
    window.removeEventListener('popstate', onChange);
  };
}

const currentSearch = () => window.location.search;
const serverSearch = () => '';

// The value of search param `key`, 1 of `values`, with the first value when the URL holds none of them.
export function useUrlState<const T extends string>(key: string, values: readonly [T, ...T[]]): [T, (next: T) => void] {
  const search = useSyncExternalStore(subscribe, currentSearch, serverSearch);
  const raw = new URLSearchParams(search).get(key);
  const value = values.find((v) => v === raw) ?? values[0];

  const setValue = useCallback(
    (next: T) => {
      const url = new URL(window.location.href);
      url.searchParams.set(key, next);
      window.history.replaceState(window.history.state, '', url);
      for (const onChange of writes) onChange();
    },
    [key],
  );

  return [value, setValue];
}
