export const useFilter = (key: string) => new URLSearchParams(location.search).get(key);
