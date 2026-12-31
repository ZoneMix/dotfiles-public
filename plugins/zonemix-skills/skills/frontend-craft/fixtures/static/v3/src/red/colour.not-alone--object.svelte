<script>
  let { items } = $props();
</script>

<ul>
  {#each items as item}
    <li class={['px-2', { 'text-kind-agent': item.done, 'opacity-50': !item.done }]}>{item.label}</li>
  {/each}
</ul>
