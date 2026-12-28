import lustre/attribute
import lustre/element
import lustre/element/html

pub fn trigger(
  popover_id: String,
  attrs: List(attribute.Attribute(msg)),
) -> List(attribute.Attribute(msg)) {
  [
    attribute.attribute("popovertarget", popover_id),
    attribute.style("anchor-name", "--popover-" <> popover_id),
    ..attrs
  ]
}

pub fn view(
  popover_id: String,
  position_area: String,
  attrs: List(attribute.Attribute(msg)),
  children: List(element.Element(msg)),
) -> element.Element(msg) {
  html.div(
    [
      attribute.id(popover_id),
      attribute.attribute("popover", "auto"),
      attribute.class("popover"),
      attribute.style("position-anchor", "--popover-" <> popover_id),
      attribute.style("position-area", position_area),
      ..attrs
    ],
    children,
  )
}
