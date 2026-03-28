import { KameleoonClient } from '@kameleoon/nodejs-sdk';
import { KameleoonVisitorCodeManager } from '@kameleoon/nodejs-visitor-code-manager';
import { KameleoonEventSource } from '@kameleoon/nodejs-event-source';
import { KameleoonRequester } from '@kameleoon/nodejs-requester';

let client: KameleoonClient | null = null;

export async function getKameleoonClient(): Promise<KameleoonClient> {
  if (client) return client;

  client = new KameleoonClient({
    siteCode: 'n1ux7flhug',
    credentials: {
      clientId: 'n1ux7flhug',
      clientSecret: 'n1ux7flhug',
    },
    externals: {
      visitorCodeManager: new KameleoonVisitorCodeManager(),
      eventSource: new KameleoonEventSource(),
      requester: new KameleoonRequester(),
    },
  });

  await client.initialize();

  return client;
}

export { KameleoonClient };
