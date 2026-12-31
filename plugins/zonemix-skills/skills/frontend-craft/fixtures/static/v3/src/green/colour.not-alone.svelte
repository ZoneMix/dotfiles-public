<script>
  let { limits, chosen } = $props();
</script>

{#each limits as n}
  <button class="px-2 py-1
          {chosen === n ? 'text-kind-agent underline' : 'hover:bg-kind-agent/10'}">
    {n}
  </button>
{/each}
