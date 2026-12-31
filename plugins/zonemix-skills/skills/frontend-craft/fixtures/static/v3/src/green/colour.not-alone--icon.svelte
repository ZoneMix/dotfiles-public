<script>
  let { name, live } = $props();
</script>

<span class="inline-flex items-center gap-1" class:text-kind-agent={live}>
  {#if live}
    <svg viewBox="0 0 8 8" class="size-2" aria-hidden="true"><path d="M0 4h8" /></svg>
  {/if}
  {name}
</span>
