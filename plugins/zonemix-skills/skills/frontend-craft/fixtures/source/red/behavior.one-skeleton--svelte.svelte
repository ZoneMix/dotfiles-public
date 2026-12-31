<script lang="ts">
  import { createQuery } from '@tanstack/svelte-query';

  const hosts = createQuery({ queryKey: ['hosts'], queryFn: () => fetch('/api/hosts').then((r) => r.json()) });
  const busy = $derived($hosts.isFetching); // red
</script>

<p>{busy ? 'Refreshing' : 'Ready'}</p>
