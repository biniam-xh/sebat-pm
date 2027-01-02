/**
 * Where a web push opens the web app (T-031). The app is served from the
 * project's `firebaseapp.com` Hosting domain, which Google sign-in already
 * accepts; the query says what to open, as the native app's push data does.
 */
export function webAppLink(projectId: string, data: Record<string, string>): string {
  const params = new URLSearchParams();
  if (data.projectId && data.taskId) {
    params.set("project", data.projectId);
    params.set("task", data.taskId);
  } else if (data.channelId) {
    params.set("channel", data.channelId);
  }
  const query = params.toString();
  return `https://${projectId}.firebaseapp.com/${query ? `?${query}` : ""}`;
}
