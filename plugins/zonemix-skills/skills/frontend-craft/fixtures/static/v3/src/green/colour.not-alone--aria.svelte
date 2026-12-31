<script>
  let { limits, chosen } = $props();
</script>

{#each limits as n}
  <button class="px-2 py-1 {chosen === n ? 'bg-kind-agent/20 text-kind-agent' : ''}"
          aria-pressed={chosen === n}>
    {n}
  </button>
{/each}
