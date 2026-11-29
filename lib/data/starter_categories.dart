/// The starter list of a "my first device" install. The IDs are the same in
/// every install, so two fresh devices share one list after they sync.
/// Never change an ID, a name or the order.
const starterCategories = <({String id, String name, String colour})>[
  (id: 'starter-food', name: 'Food', colour: '#E4572E'),
  (id: 'starter-groceries', name: 'Groceries', colour: '#76B041'),
  (id: 'starter-transport', name: 'Transport', colour: '#3F88C5'),
  (id: 'starter-bills', name: 'Bills', colour: '#F2A541'),
  (id: 'starter-housing', name: 'Housing', colour: '#8D6A9F'),
  (id: 'starter-health', name: 'Health', colour: '#D1495B'),
  (id: 'starter-shopping', name: 'Shopping', colour: '#00A6A6'),
  (id: 'starter-leisure', name: 'Leisure', colour: '#EDAE49'),
  (id: 'starter-income', name: 'Income', colour: '#2E933C'),
  (id: 'starter-other', name: 'Other', colour: '#7D8491'),
];
