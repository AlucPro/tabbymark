// The website addresses optimized media by content hash under /media/.
// Keep the same matcher in the desktop renderer so shared Markdown behavior
// remains identical, including in the layout comparison tests.
export const mediaPath = /^\/media\/[a-f0-9]{64}\.webp$/
