one of the central challenges i have (and i'm not unqiue) is keeping track of information. i read Google Docs, slack conversations, iMessages, Jira tickets, and so on. the information is fragmented across numerous systems, and right now the only thing that connects them together is me and my brain. and it's not doing a great job of it.

but i have an idea

what if we built an app that periodically takes screen shots of all my desktops and then stores that information such that an agent can pull from it to answer my questions.

for example, let's say i had a slack conversation with someone about a partner. two days later, i recall that i had a conversation about the partner, but i can't remember with whom or what the context was. with this app, i can ask the agent, "i just had a conversation about this partner, can you remind me?" and it'll pull up the details and share the context with me. best, it could also pull in any other information that's been picked up over the course of time too.

this would be a powerful solution.

a few design considerations

- we'll start by building this as a MacOS application
- it should function in the background and periodically capture the screen
- each image should be processed by an LLM
- we'll use ollama running locally and GPT-OSS to extract all the information from the images. it should grab all the text and make it searchable. but it also should consider the context and share details about it too. for example, if the text is from a google document, it should note that it was collected from a Google Document, and ideally store the URL and other data. same with a slack thread, note the conversation it's a part of. things like that.
- we'll also want to store the image locally.
- the text can be dumped into a .txt file. it should be formatted in a way where it's easy to extract information and consistent. it should have some kind of structure to it.
- this txt information should get copied into a DigitalOcean spaces container (it's an S3 compatible storage service)
- we'll have a DigitalOcean Gradient AI knowledge base setup to use that spaces container (it's an OpenSearch database configured on that container) and it will create a RAG. we'll have a DigitalOcean Gradient AI Platform Agent created that uses the KB and thus can be the agent we interact with to answer questions.
