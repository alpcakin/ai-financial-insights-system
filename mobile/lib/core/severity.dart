/// Importance levels as the backend stores them.
const _severityLabels = {1: 'Low', 2: 'Medium', 3: 'High', 4: 'Very high'};

String severityLabel(int severity) => _severityLabels[severity] ?? 'Unknown';
