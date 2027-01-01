public class ResultTrackJob extends btcdev.QueueableJob {
    public override void work() {
    }
}

btcdev.Async.Result ar = btcdev.Async.queueable(new ResultTrackJob()).enqueue();
System.assertNotEquals(null, ar);
System.assertNotEquals(null, ar.customJobId);
System.assertNotEquals(null, ar.salesforceJobId);
System.assertEquals(btcdev.Async.AsyncType.QUEUEABLE, ar.asyncType);

System.debug('PASS: ns-test-result-tracking');
