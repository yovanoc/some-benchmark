// Thread ring, C# version: 503 async tasks linked by bounded channels (capacity 1) pass a token n times;
// the task that receives 0 is written.
using System;
using System.Threading.Channels;
using System.Threading.Tasks;

class ThreadRing
{
    const int Ring = 503;

    static async Task Link(int id, ChannelReader<int> input, ChannelWriter<int> output, TaskCompletionSource<int> done)
    {
        while (true)
        {
            int t = await input.ReadAsync();
            if (t == 0)
            {
                done.TrySetResult(id);
                return;
            }
            await output.WriteAsync(t - 1);
        }
    }

    static async Task Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 5000000;
        var channels = new Channel<int>[Ring];
        for (int i = 0; i < Ring; i++) channels[i] = Channel.CreateBounded<int>(1);
        var done = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        for (int i = 0; i < Ring; i++)
        {
            _ = Link(i + 1, channels[i].Reader, channels[(i + 1) % Ring].Writer, done);
        }
        await channels[0].Writer.WriteAsync(n);
        Console.WriteLine(await done.Task);
    }
}
