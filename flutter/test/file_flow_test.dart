import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

void main() {
  test('flow waits for matching applied acknowledgement and ignores stale events', () async {
    final sent = <String>[];
    final c = JobController(() => UuidValue('00000000-0000-0000-0000-000000000000'), () => null,
        supportsFlow: () => true, sendFlow: (id, remote, paused, serial) async {
      sent.add('$id:$remote:$paused:$serial');
    });
    final job = JobProgress()..id = 42..type = JobType.transfer..state = JobState.inProgress..isRemoteToLocal = true;
    c.jobTable.add(job);
    c.requestFlow(42, true);
    expect(job.state, JobState.inProgress);
    expect(sent.single, '42:true:true:1');
    c.handleFileJobFlow({'id':'42','serial':'2','paused':'true','applied':'true'});
    expect(job.state, JobState.inProgress);
    c.handleFileJobFlow({'id':'42','serial':'1','paused':'true','applied':'true'});
    expect(job.state, JobState.paused);
    c.resumeJob(42);
    c.handleFileJobFlow({'id':'42','serial':'2','paused':'false','applied':'false'});
    expect(job.state, JobState.paused);
    expect(job.flowError, true);
    c.resumeJob(42);
    c.cancelPendingFlows();
    c.handleFileJobFlow({'id':'42','serial':'3','paused':'false','applied':'true'});
    expect(job.state, JobState.paused);
    c.clear();
  });
}
