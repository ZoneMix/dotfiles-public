<script>
  import Card from './Card.svelte';
  let { tone, busy, save } = $props();
</script>

<div class="bg-pair-hover">
  <span class={tone}>surface from a variable</span>
  <span class="text-pair-subtle" style="background: rgb(var(--pair-hover))">inline style</span>
  <span class="text-pair-subtle mark">styled in a style block</span>
  <button class="bg-pair-card text-pair-subtle disabled:bg-pair-hover" disabled={busy} onclick={save}>save</button>
  <Card>
    <span class="text-pair-subtle">surface from a component</span>
  </Card>
</div>

<p class="text-pair-subtle">surface from a parent this file cannot see</p>

<style>
  .mark {
    background-color: rgb(var(--pair-hover));
  }
</style>
