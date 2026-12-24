# Rain developer site

Open index.html locally or serve this directory as a static root. There is no install, build step, external font or analytics service. The animation in storm.js is drawn locally and respects reduced-motion settings.

Keep guide anchors in docs.html stable. When adding a chapter, update the sidebar and the search entries at the end of site.js. Search uses the curated terms on the homepage and adds the full guide text on the documentation page. Keep llms.txt aligned with the Rain CLI.

For a smoke test, try the Agent and Terminal buttons, copy a command, press / to search for WebSockets and select the result with Enter. Verify the chapter links on mobile using Browse the guides. Use the lower-right motion control to pause the scene.

## Cloudflare Pages

Use [Cloudflare’s static HTML setup](https://developers.cloudflare.com/pages/framework-guides/deploy-anything/) with the GitHub repository abradburne/rain. Choose main for production, leave the project root at the repository root, use no framework preset, set the build command to `exit 0` and publish only `site`. Check the preview URL before attaching a domain.

Add bloodrain.dev under the Pages project's Custom domains in the account holding the domain's active Cloudflare zone. Review existing DNS records first. Follow the [apex domain guide](https://developers.cloudflare.com/pages/configuration/custom-domains/). Verify HTTPS, the [extensionless documentation URL](https://developers.cloudflare.com/pages/configuration/serving-pages/), /docs#agents and /llms.txt after activation.
