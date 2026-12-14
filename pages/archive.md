---
layout: page
title: "Archive | Muhammad Rais Rahim"
display_title: Archive
permalink: /archive/
description: >-
  Notes on distributed systems, architecture trade-offs, and engineering leadership.
---

<p class="archive-intro">Notes on distributed systems, architecture trade-offs, and engineering leadership. Subscribe via <a href="{{ '/feed.xml' | relative_url }}">RSS</a>.</p>

<ul class="archive-list">
  {% for post in site.posts %}
    <li class="archive-item">
      <p class="archive-meta">
        <time datetime="{{ post.date | date_to_xmlschema }}">{{ post.date | date: "%b %-d, %Y" }}</time>
        <span aria-hidden="true">·</span>
        <span class="read-time">{% include read-time.html post=post %}</span>
      </p>
      <h2><a href="{{ post.url | relative_url }}">{{ post.title }}</a></h2>
      {% if post.description %}
        <p>{{ post.description | escape }}</p>
      {% else %}
        <p>{{ post.excerpt | strip_html | normalize_whitespace | escape }}</p>
      {% endif %}
    </li>
  {% endfor %}
</ul>
