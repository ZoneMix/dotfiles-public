<script>
  let { limits, chosen, pick } = $props();
</script>

<div class="flex rounded border overflow-hidden text-xs">
  {#each limits as n}
    <button class="px-2 py-1
           {chosen === n
             ? 'bg-pair-card text-pair-ink underline'
             : 'bg-pair-card text-pair-subtle hover:bg-pair-raised'}"
            aria-pressed={chosen === n}
            onclick={() => pick(n)}>
      {n}
    </button>
  {/each}
</div>
