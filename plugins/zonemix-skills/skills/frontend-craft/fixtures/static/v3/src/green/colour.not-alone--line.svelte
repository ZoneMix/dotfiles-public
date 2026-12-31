<script>
  let { tabs, current } = $props();
</script>

{#each tabs as tab}
  <a href={tab.href} class="border-b-2 px-2 {current === tab.id ? 'border-kind-agent text-kind-agent' : 'border-transparent'}">
    {tab.label}
  </a>
{/each}
