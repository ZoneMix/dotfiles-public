const cn = (...parts: (string | false)[]) => parts.filter(Boolean).join(' ');

export const dotClass = (live: boolean) => cn('size-2 rounded-full', live && 'bg-kind-agent animate-pulse');
