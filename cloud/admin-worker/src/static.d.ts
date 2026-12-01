// The console's files (static/), bundled as text by the Text rule in
// wrangler.jsonc and served by the Worker.
declare module "*.html" {
  const text: string;
  export default text;
}
declare module "*.css" {
  const text: string;
  export default text;
}
declare module "*.mjs" {
  const text: string;
  export default text;
}
